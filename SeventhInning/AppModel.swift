// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation
import HealthKit
import Observation
import SeventhInningCore
import UserNotifications
import WidgetKit

@MainActor
@Observable
final class AppModel {
  private enum Keys {
    static let goal = "goal"
    static let unit = "unit"
    static let window = "projectionWindowDays"
    static let basis = "progressBasis"
    static let smoothing = "trendSmoothing"
    static let model = "forecastModel"
    static let healthRequested = "healthAuthorizationRequested"
    static let notified = "notifiedMilestones"
    static let sampleMode = "sampleMode"
    static let reminderOn = "weighInReminder"
    static let reminderMinutes = "weighInReminderMinutes"
    static let weeklyOn = "weeklySummary"
    static let weeklyDay = "weeklySummaryWeekday"
    static let weeklyMinutes = "weeklySummaryMinutes"
    static let pastGoals = "pastGoals"
    static let pregnancies = "pregnancies"
    /// Kept in iCloud too, so they survive a new phone or a reinstall.
    static let synced: Set<String> = [
      goal, unit, window, basis, smoothing, model, reminderOn, reminderMinutes, weeklyOn,
      weeklyDay, weeklyMinutes, pastGoals, pregnancies,
    ]
  }

  @ObservationIgnored private let health = HealthKitService()
  /// A refresh found Health locked; run it again once the phone is unlocked.
  @ObservationIgnored private var refreshAfterUnlock = false
  /// Each chart metric's daily readings and trend, built on first use and dropped
  /// whenever the data or settings change.
  @ObservationIgnored private var seriesCache: [BodyMetric: MetricSeries] = [:]
  /// Forecasts for body fat and lean mass, fitted on first use, like `seriesCache`.
  @ObservationIgnored private var projectionCache: [BodyMetric: Projection?] = [:]

  /// Metrics the scale has actually recorded, so a weight-only scale shows no empty tabs.
  private(set) var availableMetrics: [BodyMetric] = [.weight]
  @ObservationIgnored private let defaults = UserDefaults.standard
  /// Created first, so settings from iCloud are in place before they're read.
  @ObservationIgnored private let settings = SyncedSettings(keys: Keys.synced)

  private(set) var samples: [WeightSample] = []
  private(set) var analysis = WeightAnalysis(samples: [], goal: nil)
  private(set) var goal: Goal?
  /// Goals you've finished or replaced, newest first.
  private(set) var pastGoals: [GoalRecord] = []
  /// Pregnancies, newest first. While one is going, the goal is paused.
  private(set) var pregnancies: [Pregnancy] = []

  /// The pregnancy going on now, if any. Never in sample mode.
  var activePregnancy: Pregnancy? { isSampleMode ? nil : pregnancies.active }
  private(set) var isLoading = false
  private(set) var healthConnected: Bool
  /// Showing made-up weigh-ins and a made-up goal, so the app can be tried without
  /// a scale. Nothing is read from or written to Apple Health, and the real goal is
  /// left alone.
  private(set) var isSampleMode: Bool
  /// A milestone reached since the app last looked, to celebrate when it's open.
  var celebration: Milestone?
  var lastError: String?

  var unit: WeightUnit {
    didSet {
      settings.set(unit.rawValue, forKey: Keys.unit)
      updateWidgets()
    }
  }

  /// Whether progress and milestones go by the scale reading or the trend weight.
  var progressBasis: ProgressBasis {
    didSet {
      settings.set(progressBasis.rawValue, forKey: Keys.basis)
      recompute()
      markReachedAsNotified()
    }
  }

  /// How strongly the trend weight smooths daily weigh-ins.
  var trendSmoothing: TrendSmoothing {
    didSet {
      settings.set(trendSmoothing.rawValue, forKey: Keys.smoothing)
      recompute()
      markReachedAsNotified()
    }
  }

  /// The shape of the forecast: a line, a weighted line, slowing or a curve.
  var forecastModel: ForecastModel {
    didSet {
      settings.set(forecastModel.rawValue, forKey: Keys.model)
      recompute()
    }
  }

  /// Days of weigh-ins used for the projection line.
  /// `WeightAnalysis.sinceStartWindow` (0) looks back to the goal's start.
  var projectionWindowDays: Int {
    didSet {
      settings.set(projectionWindowDays, forKey: Keys.window)
      recompute()
    }
  }

  /// A morning nudge on days without a weigh-in yet.
  var reminderOn: Bool {
    didSet {
      settings.set(reminderOn, forKey: Keys.reminderOn)
      notificationSettingsChanged()
    }
  }
  /// Minutes after midnight for the weigh-in reminder.
  var reminderMinutes: Int {
    didSet {
      settings.set(reminderMinutes, forKey: Keys.reminderMinutes)
      scheduleNotifications()
    }
  }
  /// A summary of the week, once a week.
  var weeklyOn: Bool {
    didSet {
      settings.set(weeklyOn, forKey: Keys.weeklyOn)
      notificationSettingsChanged()
    }
  }
  /// 1 is Sunday, as in `Calendar`.
  var weeklyDay: Int {
    didSet {
      settings.set(weeklyDay, forKey: Keys.weeklyDay)
      scheduleNotifications()
    }
  }
  var weeklyMinutes: Int {
    didSet {
      settings.set(weeklyMinutes, forKey: Keys.weeklyMinutes)
      scheduleNotifications()
    }
  }

  init() {
    let defaults = UserDefaults.standard
    unit = defaults.string(forKey: Keys.unit).flatMap(WeightUnit.init(rawValue:)) ?? .localeDefault
    // Defaults suit daily weigh-ins toward a long-term goal: progress by trend weight
    // with medium smoothing, so one light morning doesn't count, and a slowing
    // forecast over 8 weeks, since loss usually eases and one bad week shouldn't
    // move every date.
    projectionWindowDays =
      defaults.object(forKey: Keys.window) == nil ? 56 : defaults.integer(forKey: Keys.window)
    progressBasis =
      defaults.string(forKey: Keys.basis).flatMap(ProgressBasis.init(rawValue:)) ?? .trend
    trendSmoothing =
      defaults.string(forKey: Keys.smoothing).flatMap(TrendSmoothing.init(rawValue:)) ?? .medium
    forecastModel =
      defaults.string(forKey: Keys.model).flatMap(ForecastModel.init(rawValue:)) ?? .slowing
    reminderOn = defaults.bool(forKey: Keys.reminderOn)
    reminderMinutes =
      defaults.object(forKey: Keys.reminderMinutes) == nil
      ? 7 * 60 + 30 : defaults.integer(forKey: Keys.reminderMinutes)
    weeklyOn = defaults.bool(forKey: Keys.weeklyOn)
    weeklyDay =
      defaults.object(forKey: Keys.weeklyDay) == nil ? 1 : defaults.integer(forKey: Keys.weeklyDay)
    weeklyMinutes =
      defaults.object(forKey: Keys.weeklyMinutes) == nil
      ? 18 * 60 : defaults.integer(forKey: Keys.weeklyMinutes)
    healthConnected = defaults.bool(forKey: Keys.healthRequested)
    isSampleMode = defaults.bool(forKey: Keys.sampleMode)
    if isSampleMode {
      loadSampleData()
    } else {
      goal = Self.savedGoal(in: defaults)
    }
    pastGoals = Self.savedPastGoals(in: defaults)
    pregnancies = Self.savedPregnancies(in: defaults)
    settings.observe { [weak self] changed in self?.settingsChangedElsewhere(changed) }
  }

  private static func savedPregnancies(in defaults: UserDefaults) -> [Pregnancy] {
    defaults.data(forKey: Keys.pregnancies)
      .flatMap { try? JSONDecoder().decode([Pregnancy].self, from: $0) } ?? []
  }

  // MARK: Pregnancy

  /// Adds a pregnancy, or saves changes to one already here.
  func savePregnancy(_ pregnancy: Pregnancy) {
    let wasActive = activePregnancy != nil
    if let index = pregnancies.firstIndex(where: { $0.id == pregnancy.id }) {
      pregnancies[index] = pregnancy
    } else {
      pregnancies.append(pregnancy)
    }
    pregnancies.sort { $0.dueDate > $1.dueDate }
    pregnanciesChanged(wasActive: wasActive)
  }

  func deletePregnancy(_ pregnancy: Pregnancy) {
    let wasActive = activePregnancy != nil
    pregnancies.removeAll { $0.id == pregnancy.id }
    pregnanciesChanged(wasActive: wasActive)
  }

  private func pregnanciesChanged(wasActive: Bool) {
    settings.set(try? JSONEncoder().encode(pregnancies), forKey: Keys.pregnancies)
    // Coming back to the goal: don't announce milestones passed while it was paused.
    if wasActive, activePregnancy == nil { markReachedAsNotified() }
    recompute()
  }

  /// A starting point for the pre-pregnancy weight: the last weigh-in before it began,
  /// or failing that the first one after.
  func suggestedPrePregnancyKilograms(dueDate: Date) -> Double? {
    let start = dueDate.addingTimeInterval(-Pregnancy.fullTermWeeks * 7 * 86_400)
    return samples.last { $0.date < start }?.kilograms ?? samples.first?.kilograms
  }

  private static func savedPastGoals(in defaults: UserDefaults) -> [GoalRecord] {
    defaults.data(forKey: Keys.pastGoals)
      .flatMap { try? JSONDecoder().decode([GoalRecord].self, from: $0) } ?? []
  }

  // MARK: Past goals

  /// Puts the current goal away with how it went, then starts `newGoal` (or none).
  func replaceGoal(with newGoal: Goal?) {
    if !isSampleMode, let goal,
      let record = GoalRecord(goal: goal, analysis: analysis, unit: unit)
    {
      pastGoals.insert(record, at: 0)
      savePastGoals()
    }
    updateGoal(newGoal)
  }

  func deletePastGoals(at offsets: IndexSet) {
    pastGoals.remove(atOffsets: offsets)
    savePastGoals()
  }

  private func savePastGoals() {
    settings.set(try? JSONEncoder().encode(pastGoals), forKey: Keys.pastGoals)
  }

  private func storedInt(_ key: String) -> Int? {
    defaults.object(forKey: key) == nil ? nil : defaults.integer(forKey: key)
  }

  /// Another device changed a synced setting: show it here too.
  private func settingsChangedElsewhere(_ changed: Set<String>) {
    guard !changed.isEmpty else { return }
    if let value = defaults.string(forKey: Keys.unit).flatMap(WeightUnit.init(rawValue:)),
      value != unit
    {
      unit = value
    }
    if let value = defaults.string(forKey: Keys.basis).flatMap(ProgressBasis.init(rawValue:)),
      value != progressBasis
    {
      progressBasis = value
    }
    if let value = defaults.string(forKey: Keys.smoothing).flatMap(TrendSmoothing.init(rawValue:)),
      value != trendSmoothing
    {
      trendSmoothing = value
    }
    if let value = defaults.string(forKey: Keys.model).flatMap(ForecastModel.init(rawValue:)),
      value != forecastModel
    {
      forecastModel = value
    }
    if defaults.object(forKey: Keys.window) != nil,
      defaults.integer(forKey: Keys.window) != projectionWindowDays
    {
      projectionWindowDays = defaults.integer(forKey: Keys.window)
    }
    if defaults.bool(forKey: Keys.reminderOn) != reminderOn {
      reminderOn = defaults.bool(forKey: Keys.reminderOn)
    }
    if defaults.bool(forKey: Keys.weeklyOn) != weeklyOn {
      weeklyOn = defaults.bool(forKey: Keys.weeklyOn)
    }
    if let value = storedInt(Keys.reminderMinutes), value != reminderMinutes {
      reminderMinutes = value
    }
    if let value = storedInt(Keys.weeklyDay), value != weeklyDay { weeklyDay = value }
    if let value = storedInt(Keys.weeklyMinutes), value != weeklyMinutes { weeklyMinutes = value }
    if changed.contains(Keys.pastGoals) { pastGoals = Self.savedPastGoals(in: defaults) }
    if changed.contains(Keys.pregnancies) {
      pregnancies = Self.savedPregnancies(in: defaults)
      recompute()
    }
    if changed.contains(Keys.goal), !isSampleMode {
      goal = Self.savedGoal(in: defaults)
      recompute()
    }
  }

  private static func savedGoal(in defaults: UserDefaults) -> Goal? {
    defaults.data(forKey: Keys.goal).flatMap { try? JSONDecoder().decode(Goal.self, from: $0) }
  }

  // MARK: Sample data

  /// Try the app with five months of made-up weigh-ins and a goal.
  func startSampleMode() {
    isSampleMode = true
    defaults.set(true, forKey: Keys.sampleMode)
    loadSampleData()
  }

  /// Back to the real goal and Apple Health.
  func endSampleMode() async {
    isSampleMode = false
    defaults.set(false, forKey: Keys.sampleMode)
    samples = []
    goal = Self.savedGoal(in: defaults)
    recompute()
    await refresh()
  }

  /// Rebuilt on every refresh so the samples always end today.
  private func loadSampleData() {
    samples = SampleData.samples()
    // Keep a goal edited while trying the samples; otherwise use the sample goal.
    if goal == nil { goal = SampleData.goal(for: samples) }
    recompute()
  }

  // MARK: Health

  func connectHealth() async {
    guard HealthKitService.isAvailable else {
      lastError = "Apple Health isn't available on this device."
      return
    }
    do {
      try await health.requestAuthorization()
      healthConnected = true
      defaults.set(true, forKey: Keys.healthRequested)
      _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .sound,
      ])
      startBackgroundObservation()
      await refresh()
    } catch {
      lastError = error.localizedDescription
    }
  }

  /// Called at launch so background deliveries from Health wake the app.
  func startBackgroundObservation() {
    guard healthConnected, HealthKitService.isAvailable else { return }
    health.observeWeightChanges { [weak self] in
      await self?.refresh()
    }
  }

  func refresh() async {
    if isSampleMode { return loadSampleData() }
    guard healthConnected, HealthKitService.isAvailable else { return }
    isLoading = true
    defer { isLoading = false }
    do {
      samples = try await health.fetchSamples()
      recompute()
      await notifyNewMilestones()
    } catch let error as HKError where error.code == .errorDatabaseInaccessible {
      // Health data is encrypted while the phone is locked, and a background
      // delivery (a new weigh-in syncing) can arrive then. That isn't a failure:
      // keep what's shown and refresh once the phone is unlocked.
      refreshAfterUnlock = true
    } catch {
      lastError = error.localizedDescription
    }
  }

  /// The phone was unlocked: catch up on a refresh that found Health locked.
  func protectedDataDidBecomeAvailable() async {
    guard refreshAfterUnlock else { return }
    refreshAfterUnlock = false
    await refresh()
  }

  func addWeight(_ value: Double, on date: Date) async {
    guard !isSampleMode else { return }
    do {
      try await health.saveWeight(kilograms: unit.toKilograms(value), date: date)
      await refresh()
    } catch {
      lastError = error.localizedDescription
    }
  }

  func delete(_ sample: WeightSample) async {
    guard sample.isFromThisApp, !isSampleMode else { return }
    do {
      try await health.deleteWeight(id: sample.id)
      await refresh()
    } catch {
      lastError = error.localizedDescription
    }
  }

  // MARK: Goal

  func updateGoal(_ newGoal: Goal?) {
    goal = newGoal
    // The sample goal is only for trying things out; the real one stays saved.
    if isSampleMode {
      if newGoal == nil {
        Task { await endSampleMode() }
      } else {
        recompute()
      }
      return
    }
    if let newGoal, let data = try? JSONEncoder().encode(newGoal) {
      settings.set(data, forKey: Keys.goal)
    } else {
      settings.set(nil, forKey: Keys.goal)
    }
    recompute()
    // Don't celebrate milestones that were already behind you when the goal was set.
    defaults.set(analysis.milestones.filter(\.isReached).map(\.id), forKey: Keys.notified)
  }

  /// Earliest reading on or after `date`, in kilograms; used to fill in a starting weight.
  func weight(onOrAfter date: Date) -> Double? {
    let start = Calendar.current.startOfDay(for: date)
    return samples.first { $0.date >= start }?.kilograms
  }

  var latestKilograms: Double? { samples.last?.kilograms }

  /// Days since the last weigh-in, when it's been long enough that forecasts lag.
  var daysSinceLastWeighIn: Int? {
    guard let last = samples.last?.date else { return nil }
    let days = Calendar.current.dateComponents([.day], from: last, to: .now).day ?? 0
    return days >= 14 ? days : nil
  }

  /// Height squared from the scale's BMI readings, for goal checks.
  var heightSquared: Double? { BMIScale(samples: samples)?.heightSquared }

  /// The goal date with one setting changed, so Settings can show what each choice
  /// would do: "Goal: Apr 6, 2027", "Goal reached Mar 3", or why there's no date.
  func previewGoalDate(
    basis: ProgressBasis? = nil, smoothing: TrendSmoothing? = nil,
    model forecast: ForecastModel? = nil, window: Int? = nil
  ) -> String {
    guard let goal, !samples.isEmpty else { return "" }
    let preview = WeightAnalysis(
      samples: samples, goal: goal, basis: basis ?? progressBasis,
      smoothing: smoothing ?? trendSmoothing, model: forecast ?? forecastModel,
      projectionWindowDays: window ?? projectionWindowDays)
    guard let last = preview.milestones.last else { return "" }
    if let reached = last.reachedOn {
      return "Goal reached \(reached.formatted(.dateTime.month(.abbreviated).day()))"
    }
    if let date = last.projectedOn {
      return "Goal: \(date.formatted(.dateTime.month(.abbreviated).day().year()))"
    }
    if preview.projection == nil { return "Not enough weigh-ins yet" }
    return preview.isTrendingAway(from: goal)
      ? "No goal date: trending away" : "No goal date at this pace"
  }

  // MARK: Private

  /// A setting change can mark milestones reached after the fact: show them as
  /// reached, but don't send notifications for them.
  private func markReachedAsNotified() {
    let notified = Set(defaults.stringArray(forKey: Keys.notified) ?? [])
      .union(analysis.milestones.filter(\.isReached).map(\.id))
    defaults.set(Array(notified), forKey: Keys.notified)
  }

  private func recompute() {
    analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: progressBasis, smoothing: trendSmoothing,
      model: forecastModel, projectionWindowDays: projectionWindowDays)
    seriesCache = [:]
    projectionCache = [:]
    availableMetrics = BodyMetric.allCases.filter { metric in
      metric == .weight || samples.contains { metric.value(of: $0) != nil }
    }
    updateWidgets()
    scheduleNotifications()
  }

  // MARK: Reminders

  /// Asks for permission when a reminder is turned on, then schedules.
  private func notificationSettingsChanged() {
    if reminderOn || weeklyOn {
      Task {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
          .alert, .sound,
        ])
        scheduleNotifications()
      }
    } else {
      scheduleNotifications()
    }
  }

  private static func reminderID(daysAhead: Int) -> String { "weigh-in-reminder-\(daysAhead)" }
  private static let weeklyID = "weekly-summary"

  /// Replaces the pending reminders: one each morning for the next week, skipping today
  /// once you've weighed in, and the next weekly summary with this week's numbers. Run
  /// after every refresh, so a new weigh-in cancels today's reminder.
  private func scheduleNotifications() {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(
      withIdentifiers: (0..<8).map(Self.reminderID) + [Self.weeklyID])
    guard !isSampleMode, goal != nil || activePregnancy != nil, !samples.isEmpty else { return }
    let calendar = Calendar.current
    let now = Date.now
    let today = calendar.startOfDay(for: now)

    if reminderOn {
      let weighedInToday = samples.last.map { calendar.isDate($0.date, inSameDayAs: now) } ?? false
      for daysAhead in 0..<7 {
        if daysAhead == 0, weighedInToday { continue }
        guard let day = calendar.date(byAdding: .day, value: daysAhead, to: today),
          let fire = calendar.date(
            bySettingHour: reminderMinutes / 60, minute: reminderMinutes % 60, second: 0, of: day),
          fire > now
        else { continue }
        let content = UNMutableNotificationContent()
        content.title = "Time to weigh in"
        content.body = "Step on the scale to keep your trend and forecast up to date."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(
          dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
          repeats: false)
        center.add(
          UNNotificationRequest(
            identifier: Self.reminderID(daysAhead: daysAhead), content: content, trigger: trigger))
      }
    }

    let summary =
      if let pregnancy = activePregnancy {
        WeeklySummary.make(pregnancy: pregnancy, analysis: analysis, unit: unit, now: now)
      } else {
        goal.flatMap { WeeklySummary.make(goal: $0, analysis: analysis, unit: unit, now: now) }
      }
    if weeklyOn, let summary,
      let fire = calendar.nextDate(
        after: now,
        matching: DateComponents(
          hour: weeklyMinutes / 60, minute: weeklyMinutes % 60, weekday: weeklyDay),
        matchingPolicy: .nextTime)
    {
      let content = UNMutableNotificationContent()
      content.title = summary.title
      content.body = summary.body
      content.sound = .default
      let trigger = UNCalendarNotificationTrigger(
        dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire),
        repeats: false)
      center.add(
        UNNotificationRequest(identifier: Self.weeklyID, content: content, trigger: trigger))
    }
  }

  /// A forecast for a metric's own readings, fitted with the same shape and look-back as
  /// the weight forecast. Weight's comes from the analysis; BMI follows weight, so the
  /// chart works it out from the weight forecast instead.
  func projection(for metric: BodyMetric) -> Projection? {
    switch metric {
    case .weight: return analysis.projection
    case .bmi: return nil
    case .bodyFat, .leanMass:
      if let cached = projectionCache[metric] { return cached }
      let fitted = Projection.fit(
        series(for: metric).daily, windowDays: analysis.windowDays, model: forecastModel)
      projectionCache[metric] = fitted
      return fitted
    }
  }

  /// A metric's daily readings and trend for the chart. Weight comes from the analysis;
  /// the others are worked out once and kept until the data or settings change.
  func series(for metric: BodyMetric) -> MetricSeries {
    if metric == .weight { return MetricSeries(daily: analysis.daily, trend: analysis.trend) }
    if let cached = seriesCache[metric] { return cached }
    let daily = DailyValues.earliestPerDay(samples, metric: metric)
    let series = MetricSeries(daily: daily, trend: Trend.smoothed(daily, smoothing: trendSmoothing))
    seriesCache[metric] = series
    return series
  }

  /// Hands the widgets a fresh snapshot. Skipped until the first Health fetch, so an
  /// empty launch doesn't blank out a widget that already has data.
  private func updateWidgets() {
    // Made-up weigh-ins stay out of the widgets.
    guard !isSampleMode, !samples.isEmpty || goal == nil else { return }
    let snapshot =
      if let pregnancy = activePregnancy {
        ProgressSnapshot(pregnancy: pregnancy, goal: goal, analysis: analysis, unit: unit)
      } else {
        goal.flatMap { ProgressSnapshot(goal: $0, analysis: analysis, unit: unit) }
      }
    var previous = SnapshotStore.load()
    previous?.updated = snapshot?.updated ?? .distantPast
    guard snapshot != previous else { return }
    SnapshotStore.save(snapshot)
    WidgetCenter.shared.reloadAllTimelines()
  }

  private func notifyNewMilestones() async {
    // Milestones are paused during a pregnancy.
    guard let goal, !isSampleMode, activePregnancy == nil else { return }
    var notified = Set(defaults.stringArray(forKey: Keys.notified) ?? [])
    let newlyReached = analysis.milestones.filter { $0.isReached && !notified.contains($0.id) }
    guard !newlyReached.isEmpty else { return }

    let center = UNUserNotificationCenter.current()
    for milestone in newlyReached {
      notified.insert(milestone.id)
      let content = UNMutableNotificationContent()
      let title = milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit)
      content.title = milestone.kind == .goal ? "Goal reached! 🎉" : "Milestone: \(title)"
      content.body =
        "\(progressBasis == .scale ? "A weigh-in reached" : "Your trend weight hit") \(unit.format(milestone.targetKilograms))."
      content.sound = .default
      let request = UNNotificationRequest(
        identifier: "milestone-\(milestone.id)", content: content, trigger: nil)
      try? await center.add(request)
    }
    defaults.set(Array(notified), forKey: Keys.notified)
    celebration = newlyReached.last
  }
}

extension AppModel {
  /// "last 4 weeks", "since start": what the forecast looks back over.
  var forecastWindowDescription: String {
    switch projectionWindowDays {
    case WeightAnalysis.sinceStartWindow: "since start"
    case 90: "last 12 weeks"
    case 182: "last 6 months"
    case 365: "last year"
    case let days where days % 7 == 0: "last \(days / 7) weeks"
    case let days: "last \(days) days"
    }
  }

  /// "from the last 4 weeks", "since your start", to follow "your weigh-ins".
  var forecastWindowPhrase: String {
    projectionWindowDays == WeightAnalysis.sinceStartWindow
      ? "since your start" : "from the \(forecastWindowDescription)"
  }
}

/// One metric's daily readings and their trend line.
struct MetricSeries {
  let daily: [DataPoint]
  let trend: [DataPoint]
}
