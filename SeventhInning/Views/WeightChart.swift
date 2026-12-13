// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Charts
import SeventhInningCore
import SwiftUI

/// Weight with trend, forecast and milestones, plus body fat, lean mass and BMI from the scale.
struct WeightChart: View {
  enum ChartRange: String, CaseIterable, Identifiable {
    case month = "1M"
    case quarter = "3M"
    case half = "6M"
    case year = "1Y"
    case all = "All"
    var id: String { rawValue }

    func start(from end: Date) -> Date? {
      let cal = Calendar.current
      switch self {
      case .month: return cal.date(byAdding: .month, value: -1, to: end)
      case .quarter: return cal.date(byAdding: .month, value: -3, to: end)
      case .half: return cal.date(byAdding: .month, value: -6, to: end)
      case .year: return cal.date(byAdding: .year, value: -1, to: end)
      case .all: return nil
      }
    }
  }

  @Environment(AppModel.self) private var model
  /// Nil during a pregnancy with no goal set.
  let goal: Goal?

  /// The most points drawn per screenful: plenty for a phone-wide chart, and few enough
  /// that switching metric or range stays quick with years of weigh-ins.
  private let maxPoints = 300
  /// The most points drawn in all, however far back the history scrolls.
  private let maxTotalPoints = 3_000

  private var analysis: WeightAnalysis { model.analysis }
  private var unit: WeightUnit { model.unit }

  @State private var metric: BodyMetric = .weight
  @State private var range: ChartRange = .quarter
  @State private var showForecast = true
  /// The left edge of the visible window while scrolling through history.
  @State private var scrollPosition = Date.now
  /// How much a pinch has zoomed to, overriding the range; nil when not zoomed.
  @State private var zoomLength: TimeInterval?
  /// The window's length and middle when the current pinch began.
  @State private var pinchStart: (length: TimeInterval, middle: Date)?

  /// Zoomed in no further than a week.
  private let shortestWindow: TimeInterval = 7 * 86_400
  /// Where a finger is on the chart, while touching it.
  @State private var selectedDate: Date?

  private func display(_ value: Double) -> Double {
    metric.isMass ? unit.fromKilograms(value) : value
  }

  /// "From 201.4 lb on Sep 12 to 189.2 lb on Dec 13", for VoiceOver.
  private func summary(of points: [DataPoint]) -> String {
    guard let first = points.first, let last = points.last else { return "No readings" }
    func value(_ point: DataPoint) -> String {
      let number = display(point.value).formatted(.number.precision(.fractionLength(1)))
      return metric.isMass ? "\(number) \(unit.symbol)" : number
    }
    func day(_ point: DataPoint) -> String {
      point.date.formatted(.dateTime.month(.abbreviated).day())
    }
    return
      "From \(value(first)) on \(day(first)) to \(value(last)) on \(day(last))"
  }

  private var axisLabel: String {
    switch metric {
    case .weight, .leanMass: unit.symbol
    case .bodyFat: "%"
    case .bmi: "BMI"
    }
  }

  /// The goal, milestones and forecast: only on weight, and paused during a pregnancy.
  private var showsGoal: Bool {
    metric == .weight && goal != nil && model.activePregnancy == nil
  }

  /// One week of a pregnancy's recommended range, as weights.
  struct BandPoint {
    let date: Date
    let low: Double
    let high: Double
  }

  /// A bulk's recommended range, week by week from its start.
  private func bulkBand(goal: Goal, until end: Date) -> [BandPoint] {
    let weeks = Int((end.timeIntervalSince(goal.startDate) / (7 * 86_400)).rounded(.up))
    guard weeks > 0 else { return [] }
    return (0...weeks).compactMap { week in
      let date = goal.startDate.addingTimeInterval(Double(week) * 7 * 86_400)
      return goal.bulkRange(atWeeks: Double(week)).map {
        BandPoint(date: date, low: $0.lowerBound, high: $0.upperBound)
      }
    }
  }

  /// The recommended gain for each pregnancy, as weights, week by week.
  private func pregnancyBands() -> [(pregnancy: Pregnancy, points: [BandPoint])] {
    guard metric == .weight else { return [] }
    return model.pregnancies.compactMap { pregnancy in
      guard pregnancy.recommendedTotal != nil else { return nil }
      let end = min(pregnancy.expectedEnd, Date.now.addingTimeInterval(7 * 86_400))
      let weeks = Int(pregnancy.weeks(at: end).rounded(.up))
      guard weeks > 0 else { return nil }
      let points = (0...weeks).compactMap { week -> BandPoint? in
        let date = min(pregnancy.startDate.addingTimeInterval(Double(week) * 7 * 86_400), end)
        guard let range = pregnancy.recommendedGain(at: date) else { return nil }
        return BandPoint(
          date: date, low: pregnancy.prePregnancyKilograms + range.lowerBound,
          high: pregnancy.prePregnancyKilograms + range.upperBound)
      }
      return (pregnancy, points)
    }
  }

  /// The forecast for the chart's metric, as a value at any date and where it starts.
  /// Weight uses the goal forecast; BMI follows it through your height; body fat and
  /// lean mass are fitted to their own readings the same way. None during a pregnancy.
  private var metricForecast: (value: (Date) -> Double, start: Date)? {
    guard model.activePregnancy == nil else { return nil }
    switch metric {
    case .weight:
      guard let projection = analysis.projection else { return nil }
      return ({ projection.weight(at: $0) }, projection.anchorDate)
    case .bmi:
      guard let projection = analysis.projection, let heightSquared = model.heightSquared
      else { return nil }
      return ({ projection.weight(at: $0) / heightSquared }, projection.anchorDate)
    case .bodyFat:
      guard let projection = model.projection(for: .bodyFat) else { return nil }
      return ({ min(max(projection.weight(at: $0), 3), 70) }, projection.anchorDate)
    case .leanMass:
      guard let projection = model.projection(for: .leanMass) else { return nil }
      return ({ max(projection.weight(at: $0), 0) }, projection.anchorDate)
    }
  }

  /// The forecast line from the latest reading, capped so a slow pace doesn't squash the
  /// history into a sliver. Weight and BMI stop at the goal date, and don't show while
  /// the trend is moving away from the goal.
  private func forecastLine(lastDate: Date, visibleLength: TimeInterval) -> [DataPoint] {
    guard showForecast, let forecast = metricForecast else { return [] }
    let followsGoal = metric == .weight || metric == .bmi
    if followsGoal, let goal, analysis.isTrendingAway(from: goal) { return [] }
    let span = max(visibleLength, 30 * 86_400)
    let cap = lastDate.addingTimeInterval(span)
    let end =
      followsGoal ? min(analysis.milestones.last?.projectedOn ?? cap, cap) : cap
    guard end > forecast.start else { return [] }
    // Enough points that a slowing or curved forecast draws smoothly.
    let steps = 24
    let length = end.timeIntervalSince(forecast.start)
    return (0...steps).map { step in
      let date = forecast.start.addingTimeInterval(length * Double(step) / Double(steps))
      return DataPoint(date: date, value: forecast.value(date))
    }
  }

  /// Every metric scrolls over the same dates, from the first reading of any of them to
  /// today, so switching between them keeps the same dates on screen, and the latest
  /// view always ends at today even when a metric's last reading is older.
  private var timeline: (first: Date, latest: Date) {
    let firsts = model.availableMetrics.compactMap { model.series(for: $0).daily.first?.date }
    let lasts = model.availableMetrics.compactMap { model.series(for: $0).daily.last?.date }
    let latest = max(lasts.max() ?? .now, .now)
    return (min(firsts.min() ?? latest, latest), latest)
  }

  /// How much of the timeline a range shows at once.
  private func visibleLength(for range: ChartRange) -> TimeInterval {
    let (first, latest) = timeline
    let start = max(range.start(from: latest) ?? first, first)
    return max(latest.timeIntervalSince(start), 86_400)
  }

  /// Where the window starts when it ends at today.
  private func latestWindowStart(for range: ChartRange) -> Date {
    timeline.latest.addingTimeInterval(-visibleLength(for: range))
  }

  /// The window's length now: the pinch zoom if there is one, otherwise the range's.
  private var currentLength: TimeInterval { zoomLength ?? visibleLength(for: range) }

  var body: some View {
    let series = model.series(for: metric)
    let (firstDate, latest) = timeline
    let lastDate = series.daily.last?.date ?? latest
    // The range picks how much shows at once; everything before it is a scroll away.
    let visibleLength = currentLength
    let forecast = forecastLine(lastDate: lastDate, visibleLength: visibleLength)
    let selection = selectedDate.flatMap {
      details(at: $0, series: series, lastDate: lastDate, forecastEnd: forecast.last?.date)
    }
    let domainEnd = max(forecast.last?.date ?? latest, latest).addingTimeInterval(86_400)
    let scrolls =
      (range != .all || zoomLength != nil)
      && domainEnd.timeIntervalSince(firstDate) > visibleLength * 1.05

    // About `maxPoints` per screenful, so zooming in still shows each weigh-in.
    let screens = max(domainEnd.timeIntervalSince(firstDate) / visibleLength, 1)
    let budget = min(Int(Double(maxPoints) * screens), maxTotalPoints)
    let daily = Downsample.averaged(series.daily, maxCount: budget)
    let trend = Downsample.averaged(series.trend, maxCount: budget)

    // Fit the y axis to what's on screen, not the whole history. To keep it from
    // twitching while scrolling, it looks half a screen past each edge, so weigh-ins
    // are counted before they scroll in, and its ends snap to round numbers, so it
    // only moves when the data really calls for it.
    let margin = scrolls ? visibleLength / 2 : 0
    let shownStart = (scrolls ? scrollPosition : firstDate).addingTimeInterval(-margin)
    let shownEnd =
      (scrolls ? scrollPosition.addingTimeInterval(visibleLength) : domainEnd)
      .addingTimeInterval(margin)
    let bands = pregnancyBands()
    let yDomain = yRange(
      ([daily, trend, forecast]
        + bands.map { band in
          band.points.flatMap {
            [DataPoint(date: $0.date, value: $0.low), DataPoint(date: $0.date, value: $0.high)]
          }
        }).flatMap { $0 }.filter {
          $0.date >= shownStart && $0.date <= shownEnd
        }
        .map { display($0.value) },
      // Make room for the goal and milestone lines only around today, not when
      // scrolled back through older history.
      includeGoalLines: shownEnd >= lastDate)

    VStack(alignment: .leading, spacing: 12) {
      if model.availableMetrics.count > 1 {
        Picker("Metric", selection: metricSelection) {
          ForEach(model.availableMetrics) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
      }

      Picker("Range", selection: rangeSelection) {
        ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented)

      // Always takes its space, so the chart doesn't shift when it appears.
      Button("Back to today", systemImage: "arrow.uturn.forward", action: scrollToLatest)
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .opacity(isDefaultView ? 0 : 1)
        .disabled(isDefaultView)
        .accessibilityHidden(isDefaultView)

      Chart {
        // Pregnancies are shaded, so weight gained then reads as pregnancy weight.
        ForEach(model.pregnancies) { pregnancy in
          RectangleMark(
            xStart: .value("Start", max(pregnancy.startDate, firstDate)),
            xEnd: .value("End", min(pregnancy.expectedEnd, domainEnd))
          )
          .foregroundStyle(.pink.opacity(0.07))
          .annotation(position: .top, alignment: .leading) {
            Text("Pregnancy").font(.caption2).foregroundStyle(.pink)
          }
        }
        // A bulk's recommended pace, from its start.
        if showsGoal, let goal, goal.isBulk {
          ForEach(bulkBand(goal: goal, until: domainEnd), id: \.date) { point in
            AreaMark(
              x: .value("Date", point.date),
              yStart: .value("Recommended", display(point.low)),
              yEnd: .value("Recommended", display(point.high)),
              series: .value("Band", "Bulk")
            )
            .foregroundStyle(.green.opacity(0.12))
          }
        }
        ForEach(bands, id: \.pregnancy.id) { band in
          ForEach(band.points, id: \.date) { point in
            AreaMark(
              x: .value("Date", point.date),
              yStart: .value("Recommended", display(point.low)),
              yEnd: .value("Recommended", display(point.high)),
              series: .value("Band", band.pregnancy.id.uuidString)
            )
            .foregroundStyle(.pink.opacity(0.18))
          }
        }

        ForEach(daily, id: \.date) { point in
          PointMark(
            x: .value("Date", point.date),
            y: .value(metric.title, display(point.value))
          )
          .symbolSize(18)
          .foregroundStyle(.gray.opacity(0.6))
        }

        ForEach(trend, id: \.date) { point in
          LineMark(
            x: .value("Date", point.date),
            y: .value(metric.title, display(point.value)),
            series: .value("Series", "Trend")
          )
          .interpolationMethod(.monotone)
          .lineStyle(StrokeStyle(lineWidth: 3))
          .foregroundStyle(.blue)
        }

        ForEach(forecast, id: \.date) { point in
          LineMark(
            x: .value("Date", point.date),
            y: .value(metric.title, display(point.value)),
            series: .value("Series", "Forecast")
          )
          .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
          .foregroundStyle(.blue.opacity(0.6))
        }

        if showsGoal, let next = analysis.nextMilestone, next.kind != .goal {
          RuleMark(y: .value("Milestone", unit.fromKilograms(next.targetKilograms)))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            .foregroundStyle(.orange)
            .annotation(position: .top, alignment: .leading) {
              Text("Next milestone").font(.caption2).foregroundStyle(.orange)
            }
        }

        if showsGoal, let goal, showForecast || analysis.milestones.last?.isReached == true {
          RuleMark(y: .value("Goal", unit.fromKilograms(goal.targetKilograms)))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(.green)
            .annotation(position: .top, alignment: .leading) {
              Text("Goal").font(.caption2).foregroundStyle(.green)
            }
        }

        // On BMI, a line where each category starts, among those on screen.
        if metric == .bmi {
          ForEach(BMICategory.allCases.filter { yDomain.contains($0.lowerBound) }) { category in
            RuleMark(y: .value("BMI", category.lowerBound))
              .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
              .foregroundStyle(category.color.opacity(0.8))
              .annotation(position: .top, alignment: .trailing) {
                Text(category.title).font(.caption2).foregroundStyle(.secondary)
              }
          }
        }

        if let selection {
          RuleMark(x: .value("Selected", selection.date))
            .foregroundStyle(Color.gray.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(
              position: .top, spacing: 4,
              overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
            ) {
              SelectionCard(
                selection: selection, showsComposition: metric == .weight,
                bmiCategory: metric == .bmi
                  ? selection.reading.map { BMICategory(bmi: $0).title } : nil,
                bodyWeight: metric == .weight
                  ? goal.flatMap { goal in
                    (selection.trend ?? selection.reading ?? selection.forecast).map {
                      BodyWeightPercent.format(goal.bodyWeightChangePercent(at: $0))
                    }
                  } : nil,
                pregnancy: metric == .weight
                  ? model.pregnancies.containing(selection.date).flatMap { pregnancy in
                    (selection.reading ?? selection.trend).map {
                      "Week \(pregnancy.weekNumber(at: selection.date)) · \(unit.formatDelta(pregnancy.gain(at: $0)))"
                    }
                  } : nil
              ) {
                valueText($0)
              }
            }
          if let value = selection.reading ?? selection.forecast {
            PointMark(
              x: .value("Selected", selection.date),
              y: .value(metric.title, display(value))
            )
            .symbolSize(70)
            .foregroundStyle(.blue)
          }
        }
      }
      .chartXSelection(value: $selectedDate)
      .sensoryFeedback(.selection, trigger: selection?.date)
      .chartXScale(domain: firstDate...domainEnd)
      .chartYScale(domain: yDomain)
      .animation(.easeInOut(duration: 0.25), value: yDomain)
      .chartYAxisLabel(axisLabel)
      // Always scrollable, so switching range or metric never swaps the chart out and
      // loses its place; when everything fits, the window is the whole timeline.
      .chartScrollableAxes(.horizontal)
      .chartXVisibleDomain(
        length: scrolls ? visibleLength : domainEnd.timeIntervalSince(firstDate)
      )
      .chartScrollPosition(x: $scrollPosition)
      // Pinch to zoom: spread to see fewer days, pinch to see more, around the middle.
      .simultaneousGesture(
        MagnifyGesture()
          .onChanged { value in
            let start =
              pinchStart
              ?? (visibleLength, scrollPosition.addingTimeInterval(visibleLength / 2))
            if pinchStart == nil { pinchStart = start }
            zoom(
              to: start.length / value.magnification, around: start.middle,
              first: firstDate, end: domainEnd)
          }
          .onEnded { _ in pinchStart = nil }
      )
      .accessibilityZoomAction { action in
        let middle = scrollPosition.addingTimeInterval(visibleLength / 2)
        zoom(
          to: action.direction == .zoomIn ? visibleLength / 1.5 : visibleLength * 1.5,
          around: middle, first: firstDate, end: domainEnd)
      }
      .frame(height: 260)
      .accessibilityLabel("\(metric.title) chart")
      .accessibilityValue(summary(of: daily))
      .onAppear { scrollToLatest() }
      .overlay {
        if daily.isEmpty {
          Text("No \(metric.title.lowercased()) readings yet")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      if metricForecast != nil {
        Toggle(showsGoal ? "Show forecast to goal" : "Show forecast", isOn: $showForecast)
          .font(.footnote)
      }
      if metric != .weight {
        Text(
          metric == .bmi
            ? "The solid line is the smoothed trend. The dashed forecast follows your weight forecast, using the height from your scale's BMI."
            : "The solid line is the smoothed trend; the dashed one forecasts it from your recent pace, using the same forecast settings as weight. Body composition comes from the scale's bioimpedance estimate, so watch the trend more than single readings."
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
      }
    }
  }

  /// The day nearest a touch, or the forecast for a date past the latest weigh-in.
  private func details(
    at date: Date, series: MetricSeries, lastDate: Date, forecastEnd: Date?
  ) -> ChartSelection? {
    if date > lastDate, let forecastEnd, date <= forecastEnd, let forecast = metricForecast {
      return ChartSelection(date: date, forecast: forecast.value(date))
    }
    let points = series.daily
    guard !points.isEmpty else { return nil }
    // The first point at or after `date`, then whichever neighbour is nearer.
    var low = 0
    var high = points.count - 1
    while low < high {
      let middle = (low + high) / 2
      if points[middle].date < date { low = middle + 1 } else { high = middle }
    }
    var index = low
    if index > 0,
      abs(points[index - 1].date.timeIntervalSince(date))
        < abs(points[index].date.timeIntervalSince(date))
    {
      index -= 1
    }
    let point = points[index]
    let trend = index < series.trend.count ? series.trend[index].value : nil
    return ChartSelection(
      date: point.date, reading: point.value, trend: trend,
      sample: model.samples.first { $0.date == point.date })
  }

  /// A value of the chart's metric in its unit: "182.4 lb", "24.1%", "29.4".
  private func valueText(_ value: Double) -> String {
    switch metric {
    case .weight, .leanMass: unit.format(value)
    case .bodyFat: "\(value.formatted(.number.precision(.fractionLength(1))))%"
    case .bmi: value.formatted(.number.precision(.fractionLength(1)))
    }
  }

  /// Picking a metric keeps the range and any zoom, and goes to today, with nothing
  /// selected.
  private var metricSelection: Binding<BodyMetric> {
    Binding(
      get: { metric },
      set: { newMetric in
        // Set together, so the chart never draws the new metric at the old place.
        selectedDate = nil
        scrollPosition = timeline.latest.addingTimeInterval(-currentLength)
        metric = newMetric
      })
  }

  /// Picking a range sizes the window for it, ending at today.
  private var rangeSelection: Binding<ChartRange> {
    Binding(
      get: { range },
      set: { newRange in
        selectedDate = nil
        zoomLength = nil
        scrollPosition = latestWindowStart(for: newRange)
        range = newRange
      })
  }

  /// Back to the range's own zoom, ending at today.
  private func scrollToLatest() {
    selectedDate = nil
    zoomLength = nil
    scrollPosition = latestWindowStart(for: range)
  }

  /// Sets the window to `length` (between a week and the whole timeline), keeping
  /// `middle` in the middle where it can.
  private func zoom(to length: TimeInterval, around middle: Date, first: Date, end: Date) {
    let whole = end.timeIntervalSince(first)
    let length = min(max(length, shortestWindow), whole)
    selectedDate = nil
    zoomLength = length
    let start = middle.addingTimeInterval(-length / 2)
    scrollPosition = min(max(start, first), end.addingTimeInterval(-length))
  }

  /// Showing today at the range's own zoom. (A touch selection ends when the finger
  /// lifts, so it doesn't count; otherwise the button would flicker in mid-drag.)
  private var isDefaultView: Bool {
    zoomLength == nil
      && (range == .all
        || abs(scrollPosition.timeIntervalSince(latestWindowStart(for: range))) < 86_400)
  }

  /// The y range for the values on screen, padded a little, plus the goal and next
  /// milestone lines when they're drawn.
  private func yRange(_ values: [Double], includeGoalLines: Bool) -> ClosedRange<Double> {
    var values = values
    if showsGoal, includeGoalLines {
      if let next = analysis.nextMilestone, next.kind != .goal {
        values.append(unit.fromKilograms(next.targetKilograms))
      }
      if let goal, showForecast || analysis.milestones.last?.isReached == true {
        values.append(unit.fromKilograms(goal.targetKilograms))
      }
    }
    guard let low = values.min(), let high = values.max() else { return 0...1 }
    let padding = max((high - low) * 0.08, 0.5)
    // Round outward to a step that suits the span: 1, 2, 5 or 10 units.
    let span = high - low + 2 * padding
    let step: Double = span <= 8 ? 1 : span <= 20 ? 2 : span <= 50 ? 5 : 10
    let bottom = ((low - padding) / step).rounded(.down) * step
    let top = ((high + padding) / step).rounded(.up) * step
    return bottom...top
  }
}

/// What the chart shows for a touched day.
struct ChartSelection {
  var date: Date
  /// That day's weigh-in, in the chart's metric.
  var reading: Double? = nil
  var trend: Double? = nil
  /// The forecast, for a date past the latest weigh-in.
  var forecast: Double? = nil
  /// The weigh-in itself, for its body fat and lean mass.
  var sample: WeightSample? = nil
}

/// The small card above the line where the chart is touched.
private struct SelectionCard: View {
  @Environment(AppModel.self) private var model
  let selection: ChartSelection
  let showsComposition: Bool
  var bmiCategory: String? = nil
  /// The change since the start as a percent of body weight, on the weight chart.
  var bodyWeight: String? = nil
  /// "Week 24 · +7.1 kg" on a day during a pregnancy.
  var pregnancy: String? = nil
  let format: (Double) -> String

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(selection.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        .font(.caption2)
        .foregroundStyle(.secondary)
      if let reading = selection.reading { row("Scale", format(reading)) }
      if let trend = selection.trend { row("Trend", format(trend)) }
      if let forecast = selection.forecast { row("Forecast", format(forecast)) }
      if let bmiCategory { row("Category", bmiCategory) }
      if let bodyWeight { row("Body weight", bodyWeight) }
      if let pregnancy { row("Pregnancy", pregnancy) }
      if showsComposition, let sample = selection.sample {
        if let fat = sample.bodyFatPercent {
          row("Body fat", "\(fat.formatted(.number.precision(.fractionLength(1))))%")
        }
        if let lean = sample.leanKilograms { row("Lean", model.unit.format(lean)) }
      }
    }
    .padding(8)
    .frame(minWidth: 130)
    // Solid, not a material: a material over the light card blends in and lets the
    // chart's lines show through in light mode.
    .background(
      RoundedRectangle(cornerRadius: 8)
        .fill(Color(uiColor: .systemBackground))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 8)
        .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
    )
  }

  private func row(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label).foregroundStyle(.secondary)
      Spacer(minLength: 8)
      Text(value).fontWeight(.semibold)
    }
    .font(.caption)
  }
}
