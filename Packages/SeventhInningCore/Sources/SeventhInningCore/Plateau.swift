// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// The trend has barely moved toward the goal for a while.
public struct Plateau: Equatable, Sendable {
  /// How long it's been flat, in whole weeks of days (21, 28, ...).
  public let days: Int
  /// The trend's change over that time, in kilograms.
  public let changeKilograms: Double
}

extension WeightAnalysis {
  /// The trend weight `days` before its latest point, or the nearest one before that.
  public func trendKilograms(daysBeforeLatest days: Int) -> Double? {
    guard let last = trend.last else { return nil }
    let cutoff = last.date.addingTimeInterval(-Double(days) * 86_400)
    return trend.last { $0.date <= cutoff }?.value
  }

  /// A plateau: for at least 3 weeks, with regular weigh-ins, the trend has moved less
  /// than a quarter of a percent of the starting weight toward the goal (about half a
  /// pound at 200 lb), and not clearly away from it either. Nil once the goal is reached,
  /// or when the last weigh-in is more than 3 days old.
  public func plateau(goal: Goal, now: Date = .now) -> Plateau? {
    guard let last = trend.last, now.timeIntervalSince(last.date) <= 3 * 86_400,
      milestones.last?.isReached != true
    else { return nil }
    let threshold = goal.startKilograms * 0.0025
    var found: Plateau?
    for days in stride(from: 21, through: 182, by: 7) {
      let windowStart = last.date.addingTimeInterval(-Double(days) * 86_400)
      // Weigh-ins on at least a third of the days, so a gap doesn't look flat.
      guard daily.count(where: { $0.date >= windowStart }) * 3 >= days,
        let earlier = trendKilograms(daysBeforeLatest: days)
      else { break }
      let change = last.value - earlier
      guard abs(change) < threshold else { break }
      found = Plateau(days: days, changeKilograms: change)
    }
    return found
  }
}

/// The text of the weekly summary notification.
public struct WeeklySummary: Equatable, Sendable {
  public let title: String
  public let body: String

  /// "−1.4 lb this week · −6.2% body weight since you started. Next: 10% of the way,
  /// around Jan 9." Nil until there's a trend to report.
  public static func make(goal: Goal, analysis: WeightAnalysis, unit: WeightUnit, now: Date = .now)
    -> WeeklySummary?
  {
    guard let current = analysis.currentKilograms, let trendNow = analysis.trend.last?.value
    else { return nil }
    var parts: [String] = []
    if let weekAgo = analysis.trendKilograms(daysBeforeLatest: 7) {
      parts.append("\(unit.formatDelta(trendNow - weekAgo)) this week")
    }
    parts.append("\(goal.bodyWeightChangeText(at: current)) since you started")
    var body = parts.joined(separator: " · ") + "."
    if let next = analysis.nextMilestone {
      let title = next.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit)
      if let date = next.projectedOn {
        let day = date.formatted(.dateTime.month(.abbreviated).day())
        body += next.kind == .goal ? " Goal around \(day)." : " Next: \(title), around \(day)."
      } else {
        body += next.kind == .goal ? "" : " Next: \(title)."
      }
    } else {
      body += " Goal reached!"
    }
    if let pace = analysis.bulkPace(goal: goal) {
      body +=
        " Pace \(pace.weeklyPercent.formatted(.number.precision(.fractionLength(2))))% a week (recommended \(pace.recommended.lowerBound.formatted())–\(pace.recommended.upperBound.formatted())%)."
    }
    if analysis.plateau(goal: goal, now: now) != nil {
      body += " Holding steady lately; that's normal."
    }
    return WeeklySummary(title: "Your week", body: body)
  }

  /// During a pregnancy: "Week 24 · +7.1 kg so far. Recommended by now: 5.9 to
  /// 8.3 kg."
  public static func make(
    pregnancy: Pregnancy, analysis: WeightAnalysis, unit: WeightUnit, now: Date = .now
  ) -> WeeklySummary? {
    guard let current = analysis.currentKilograms else { return nil }
    var body =
      "Week \(pregnancy.weekNumber(at: now)) · \(unit.formatDelta(pregnancy.gain(at: current))) so far."
    if let range = pregnancy.recommendedGain(at: now) {
      body +=
        " Recommended by now: \(unit.number(range.lowerBound)) to \(unit.format(range.upperBound))."
    }
    return WeeklySummary(title: "Your week", body: body)
  }
}
