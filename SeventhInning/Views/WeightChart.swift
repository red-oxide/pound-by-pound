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
  let goal: Goal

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

  private func display(_ value: Double) -> Double {
    metric.isMass ? unit.fromKilograms(value) : value
  }

  private var axisLabel: String {
    switch metric {
    case .weight, .leanMass: unit.symbol
    case .bodyFat: "%"
    case .bmi: "BMI"
    }
  }

  private var showsGoal: Bool { metric == .weight }

  /// Projection drawn from the latest reading to the goal, capped so a slow pace doesn't
  /// squash the history into a sliver.
  private func forecastLine(lastDate: Date, visibleLength: TimeInterval) -> [DataPoint] {
    guard showsGoal, showForecast, let projection = analysis.projection,
      !analysis.isTrendingAway(from: goal)
    else { return [] }
    let span = max(visibleLength, 30 * 86_400)
    let cap = lastDate.addingTimeInterval(span)
    let end = min(analysis.milestones.last?.projectedOn ?? cap, cap)
    guard end > projection.anchorDate else { return [] }
    // Enough points that a slowing or curved forecast draws smoothly.
    let steps = 24
    let length = end.timeIntervalSince(projection.anchorDate)
    return (0...steps).map { step in
      let date = projection.anchorDate.addingTimeInterval(length * Double(step) / Double(steps))
      return DataPoint(date: date, value: projection.weight(at: date))
    }
  }

  var body: some View {
    let series = model.series(for: metric)
    let firstDate = series.daily.first?.date ?? .now
    let lastDate = series.daily.last?.date ?? .now
    // The range picks how much shows at once; everything before it is a scroll away.
    let windowStart = max(range.start(from: lastDate) ?? firstDate, firstDate)
    let visibleLength = max(lastDate.timeIntervalSince(windowStart), 86_400)
    let forecast = forecastLine(lastDate: lastDate, visibleLength: visibleLength)
    let domainEnd = max(forecast.last?.date ?? lastDate, lastDate).addingTimeInterval(86_400)
    let scrolls = range != .all && domainEnd.timeIntervalSince(firstDate) > visibleLength * 1.05

    // About `maxPoints` per screenful, so zooming in still shows each weigh-in.
    let screens = max(domainEnd.timeIntervalSince(firstDate) / visibleLength, 1)
    let budget = min(Int(Double(maxPoints) * screens), maxTotalPoints)
    let daily = Downsample.averaged(series.daily, maxCount: budget)
    let trend = Downsample.averaged(series.trend, maxCount: budget)

    // Fit the y axis to what's on screen, not the whole history.
    let shownStart = scrolls ? scrollPosition : firstDate
    let shownEnd = scrolls ? scrollPosition.addingTimeInterval(visibleLength) : domainEnd
    let yDomain = yRange(
      [daily, trend, forecast].flatMap { $0 }.filter {
        $0.date >= shownStart && $0.date <= shownEnd
      }
      .map { display($0.value) },
      // Make room for the goal and milestone lines only around today, not when
      // scrolled back through older history.
      includeGoalLines: shownEnd >= lastDate)

    VStack(alignment: .leading, spacing: 12) {
      if model.availableMetrics.count > 1 {
        Picker("Metric", selection: $metric) {
          ForEach(model.availableMetrics) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
      }

      Picker("Range", selection: $range) {
        ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented)

      Chart {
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

        if showsGoal, showForecast || analysis.milestones.last?.isReached == true {
          RuleMark(y: .value("Goal", unit.fromKilograms(goal.targetKilograms)))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(.green)
            .annotation(position: .top, alignment: .leading) {
              Text("Goal").font(.caption2).foregroundStyle(.green)
            }
        }
      }
      .chartXScale(domain: firstDate...domainEnd)
      .chartYScale(domain: yDomain)
      .chartYAxisLabel(axisLabel)
      .modifier(
        HorizontalScroll(enabled: scrolls, visibleLength: visibleLength, position: $scrollPosition)
      )
      .frame(height: 260)
      .onAppear { scrollToLatest(lastDate: lastDate, visibleLength: visibleLength) }
      .onChange(of: range) { scrollToLatest(lastDate: lastDate, visibleLength: visibleLength) }
      .onChange(of: metric) { scrollToLatest(lastDate: lastDate, visibleLength: visibleLength) }
      .overlay {
        if daily.isEmpty {
          Text("No \(metric.title.lowercased()) readings yet")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      if showsGoal {
        Toggle("Show forecast to goal", isOn: $showForecast)
          .font(.footnote)
      } else {
        Text(
          "Line shows the smoothed trend. Body composition comes from the scale's bioimpedance estimate, so watch the trend more than single readings."
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
      }
    }
  }

  /// Shows the latest weigh-ins, at the right of the window.
  private func scrollToLatest(lastDate: Date, visibleLength: TimeInterval) {
    scrollPosition = lastDate.addingTimeInterval(-visibleLength)
  }

  /// The y range for the values on screen, padded a little, plus the goal and next
  /// milestone lines when they're drawn.
  private func yRange(_ values: [Double], includeGoalLines: Bool) -> ClosedRange<Double> {
    var values = values
    if showsGoal, includeGoalLines {
      if let next = analysis.nextMilestone, next.kind != .goal {
        values.append(unit.fromKilograms(next.targetKilograms))
      }
      if showForecast || analysis.milestones.last?.isReached == true {
        values.append(unit.fromKilograms(goal.targetKilograms))
      }
    }
    guard let low = values.min(), let high = values.max() else { return 0...1 }
    let padding = max((high - low) * 0.08, 0.5)
    return (low - padding)...(high + padding)
  }
}

/// Lets the chart scroll sideways through history, showing `visibleLength` at a time.
private struct HorizontalScroll: ViewModifier {
  let enabled: Bool
  let visibleLength: TimeInterval
  @Binding var position: Date

  func body(content: Content) -> some View {
    if enabled {
      content
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: visibleLength)
        .chartScrollPosition(x: $position)
    } else {
      content
    }
  }
}
