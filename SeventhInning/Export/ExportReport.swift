// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Charts
import SeventhInningCore
import SwiftUI

/// Builds the export files: a PDF report and CSV spreadsheets.
@MainActor
struct ExportBuilder {
  let model: AppModel
  let options: ExportOptions

  struct Output {
    let files: [URL]
    let summary: String
  }

  func build() throws -> Output {
    let (from, to) = options.bounds(goal: model.goal)
    let rows = Export.rows(
      samples: model.samples, trend: model.analysis.trend, from: from, to: to)
    let folder = FileManager.default.temporaryDirectory
      .appending(path: "Export-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let stamp = Date.now.formatted(.iso8601.year().month().day())
    let name = "\(AppInfo.name) \(stamp)"
    var files: [URL] = []

    if options.pdf {
      let url = folder.appending(path: "\(name).pdf")
      try ReportPDF(model: model, options: options, rows: rows, from: from, to: to).write(to: url)
      files.append(url)
    }
    if options.csv {
      let url = folder.appending(path: "\(name) weigh-ins.csv")
      try Export.weighInsCSV(
        rows, fields: Array(options.fields), goal: model.goal, unit: model.unit,
        pregnancies: model.pregnancies
      )
      .write(to: url, atomically: true, encoding: .utf8)
      files.append(url)
      if let goal = model.goal, !model.analysis.milestones.isEmpty {
        let url = folder.appending(path: "\(name) milestones.csv")
        try Export.milestonesCSV(model.analysis.milestones, goal: goal, unit: model.unit)
          .write(to: url, atomically: true, encoding: .utf8)
        files.append(url)
      }
    }
    return Output(files: files, summary: summaryText(rows: rows))
  }

  /// A few plain lines for an email body.
  private func summaryText(rows: [ExportRow]) -> String {
    let unit = model.unit
    var lines = ["\(AppInfo.name) export: \(rangeDescription(rows: rows))."]
    if let first = rows.first, let last = rows.last {
      let change = last.sample.kilograms - first.sample.kilograms
      lines.append(
        "\(rows.count) weigh-ins, \(unit.format(first.sample.kilograms)) to \(unit.format(last.sample.kilograms)) (\(unit.formatDelta(change)))."
      )
    }
    if let goal = model.goal, let current = model.analysis.currentKilograms {
      lines.append(
        "Now \(unit.format(current)), \(goal.bodyWeightChangeText(at: current)) since \(goal.startDate.formatted(date: .abbreviated, time: .omitted)); goal \(unit.format(goal.targetKilograms))."
      )
    }
    return lines.joined(separator: "\n")
  }

  func rangeDescription(rows: [ExportRow]) -> String {
    guard let first = rows.first?.sample.date, let last = rows.last?.sample.date else {
      return "no weigh-ins"
    }
    let style = Date.FormatStyle(date: .abbreviated, time: .omitted)
    return "\(first.formatted(style)) – \(last.formatted(style))"
  }
}

/// The PDF report: summary and milestones, charts, then a table of weigh-ins, on US
/// Letter pages.
@MainActor
struct ReportPDF {
  let model: AppModel
  let options: ExportOptions
  let rows: [ExportRow]
  let from: Date?
  let to: Date?

  static let page = CGSize(width: 612, height: 792)
  static let rowsPerPage = 38

  func write(to url: URL) throws {
    var box = CGRect(origin: .zero, size: Self.page)
    guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else {
      throw CocoaError(.fileWriteUnknown)
    }
    let pages = pageViews()
    for (index, content) in pages.enumerated() {
      let page = ReportPage(
        title: title, subtitle: subtitle, number: index + 1, count: pages.count
      ) { content }
      let renderer = ImageRenderer(content: page)
      renderer.proposedSize = ProposedViewSize(Self.page)
      renderer.render { _, render in
        context.beginPDFPage(nil)
        render(context)
        context.endPDFPage()
      }
    }
    context.closePDF()
  }

  private var title: String { "\(AppInfo.name) report" }

  private var subtitle: String {
    let made = Date.now.formatted(date: .long, time: .omitted)
    let sample = model.isSampleMode ? " · Sample data" : ""
    return
      "\(ExportBuilder(model: model, options: options).rangeDescription(rows: rows)) · Made \(made)\(sample)"
  }

  private func pageViews() -> [AnyView] {
    var pages: [AnyView] = []
    let goal = model.goal
    if options.summary || options.milestones, let goal {
      pages.append(
        AnyView(
          SummaryPage(
            model: model, goal: goal, rows: rows, showSummary: options.summary,
            showMilestones: options.milestones)))
    }
    let metrics = BodyMetric.allCases.filter {
      options.charts.contains($0) && model.availableMetrics.contains($0)
    }
    for pair in stride(from: 0, to: metrics.count, by: 2) {
      let onPage = Array(metrics[pair..<min(pair + 2, metrics.count)])
      pages.append(
        AnyView(
          VStack(alignment: .leading, spacing: 24) {
            ForEach(onPage, id: \.self) { metric in
              ReportChart(
                model: model, metric: metric, goal: goal, from: from, to: to,
                showTrend: options.showTrend, showGoal: options.showGoalLine)
            }
          }))
    }
    if options.table, !rows.isEmpty {
      let fields = ExportField.allCases.filter(options.fields.contains)
      for start in stride(from: 0, to: rows.count, by: Self.rowsPerPage) {
        let slice = Array(rows[start..<min(start + Self.rowsPerPage, rows.count)])
        pages.append(
          AnyView(
            ReportTable(
              rows: slice, fields: fields, goal: goal, unit: model.unit,
              pregnancies: model.pregnancies)))
      }
    }
    if pages.isEmpty {
      pages.append(AnyView(Text("No weigh-ins in this range.").foregroundStyle(.secondary)))
    }
    return pages
  }
}

/// A page: header, content, and page number, black on white.
private struct ReportPage<Content: View>: View {
  let title: String
  let subtitle: String
  let number: Int
  let count: Int
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(size: 18, weight: .bold, design: .rounded))
        Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary)
      }
      Divider()
      content
      Spacer(minLength: 0)
      HStack {
        Text("Estimates from your own weigh-ins, not medical advice.")
        Spacer()
        Text("Page \(number) of \(count)")
      }
      .font(.system(size: 8))
      .foregroundStyle(.secondary)
    }
    .padding(40)
    .frame(width: ReportPDF.page.width, height: ReportPDF.page.height, alignment: .topLeading)
    .background(.white)
    .environment(\.colorScheme, .light)
  }
}

private struct SummaryPage: View {
  let model: AppModel
  let goal: Goal
  let rows: [ExportRow]
  let showSummary: Bool
  let showMilestones: Bool

  var body: some View {
    let unit = model.unit
    let analysis = model.analysis
    VStack(alignment: .leading, spacing: 18) {
      if showSummary {
        section("Goal") {
          line("Start", "\(unit.format(goal.startKilograms)) on \(date(goal.startDate))")
          line(
            "Goal",
            "\(unit.format(goal.targetKilograms)) (\(goal.bodyWeightChangeText(at: goal.targetKilograms)))"
          )
          if let target = goal.targetDate { line("Target date", date(target)) }
        }
        if let current = analysis.currentKilograms {
          section("Now") {
            line(
              model.progressBasis == .trend ? "Trend weight" : "Latest weigh-in",
              unit.format(current))
            line(
              "Since start",
              "\(unit.formatDelta(current - goal.startKilograms)) · \(goal.bodyWeightChangeText(at: current))"
            )
            line(
              "Progress",
              "\(Int((min(max(goal.progress(at: current), 0), 1) * 100).rounded()))% of the way")
            if let bmi = model.samples.last(where: { $0.bmi != nil })?.bmi {
              line(
                "BMI",
                "\(bmi.formatted(.number.precision(.fractionLength(1)))) · \(BMICategory(bmi: bmi).title)"
              )
            }
          }
        }
        if let first = rows.first, let last = rows.last {
          section("In this report") {
            line("Weigh-ins", "\(rows.count)")
            line(
              "From", "\(unit.format(first.sample.kilograms)) on \(date(first.sample.date))")
            line("To", "\(unit.format(last.sample.kilograms)) on \(date(last.sample.date))")
            line(
              "Change",
              "\(unit.formatDelta(last.sample.kilograms - first.sample.kilograms)) · \(BodyWeightPercent.format((last.sample.kilograms - first.sample.kilograms) / first.sample.kilograms * 100)) body weight"
            )
          }
        }
        if let projection = analysis.projection {
          section("Forecast") {
            line("Pace", "\(unit.formatDelta(projection.kilogramsPerWeek)) / week")
            if let goalDate = analysis.milestones.last?.projectedOn {
              line("Goal on pace for", date(goalDate))
            }
            if let scale = BMIScale(samples: model.samples) {
              ForEach(analysis.bmiCrossings(goal: goal, scale: scale)) { crossing in
                line(
                  "\(crossing.from.title) → \(crossing.to.title)",
                  crossing.projectedOn.map(date) ?? "No date yet")
              }
            }
          }
        }
      }
      if showMilestones {
        section("Milestones") {
          ForEach(analysis.milestones) { milestone in
            HStack {
              Text(milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit))
                .frame(width: 170, alignment: .leading)
              Text(unit.format(milestone.targetKilograms)).frame(width: 80, alignment: .leading)
              Text(
                BodyWeightPercent.format(
                  goal.bodyWeightChangePercent(at: milestone.targetKilograms))
              )
              .frame(width: 60, alignment: .leading)
              Spacer()
              if let reached = milestone.reachedOn {
                Text("Reached \(date(reached))")
              } else if let projected = milestone.projectedOn {
                Text("Forecast \(date(projected))").foregroundStyle(.secondary)
              } else {
                Text("No date yet").foregroundStyle(.secondary)
              }
            }
            .font(.system(size: 10))
          }
        }
      }
    }
  }

  private func date(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

  private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.system(size: 12, weight: .semibold))
      content()
    }
  }

  private func line(_ label: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).foregroundStyle(.secondary).frame(width: 170, alignment: .leading)
      Text(value)
    }
    .font(.system(size: 10))
  }
}

/// One metric over the report's dates: the readings, the trend, and the goal.
private struct ReportChart: View {
  let model: AppModel
  let metric: BodyMetric
  let goal: Goal?
  let from: Date?
  let to: Date?
  let showTrend: Bool
  let showGoal: Bool

  private func inRange(_ points: [DataPoint]) -> [DataPoint] {
    points.filter { point in
      (from.map { point.date >= $0 } ?? true) && (to.map { point.date < $0 } ?? true)
    }
  }

  private func display(_ value: Double) -> Double {
    metric.isMass ? model.unit.fromKilograms(value) : value
  }

  var body: some View {
    let series = model.series(for: metric)
    let daily = Downsample.averaged(inRange(series.daily), maxCount: 400)
    let trend = Downsample.averaged(inRange(series.trend), maxCount: 400)
    let label = metric.isMass ? "\(metric.title) (\(model.unit.symbol))" : metric.title
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.system(size: 12, weight: .semibold))
      Chart {
        ForEach(daily, id: \.date) { point in
          PointMark(x: .value("Date", point.date), y: .value(label, display(point.value)))
            .symbolSize(10)
            .foregroundStyle(.gray.opacity(0.6))
        }
        if showTrend {
          ForEach(trend, id: \.date) { point in
            LineMark(x: .value("Date", point.date), y: .value(label, display(point.value)))
              .foregroundStyle(.orange)
              .lineStyle(StrokeStyle(lineWidth: 2))
          }
        }
        if showGoal, metric == .weight, let goal {
          RuleMark(y: .value("Goal", display(goal.targetKilograms)))
            .foregroundStyle(.green)
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            .annotation(position: .top, alignment: .trailing) {
              Text("Goal").font(.system(size: 8)).foregroundStyle(.green)
            }
        }
      }
      .chartYScale(domain: .automatic(includesZero: false))
      .font(.system(size: 8))
      .frame(height: 280)
    }
  }
}

/// A page of the weigh-ins table.
private struct ReportTable: View {
  let rows: [ExportRow]
  let fields: [ExportField]
  let goal: Goal?
  let unit: WeightUnit
  let pregnancies: [Pregnancy]

  var body: some View {
    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 3) {
      GridRow {
        Text("Date")
        ForEach(fields) { field in Text(header(field)) }
      }
      .font(.system(size: 9, weight: .semibold))
      Divider()
      ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
        GridRow {
          Text(
            row.sample.date.formatted(.dateTime.year().month(.abbreviated).day().hour().minute()))
          ForEach(fields) { field in Text(cell(field, row)).lineLimit(1) }
        }
        .font(.system(size: 9))
      }
    }
  }

  private func header(_ field: ExportField) -> String {
    switch field {
    case .weight: "Weight"
    case .trend: "Trend"
    case .bodyWeightChange: "Change"
    case .bodyFat: "Fat %"
    case .leanMass: "Lean"
    case .bmi: "BMI"
    case .pregnancyWeek: "Preg. wk"
    case .source: "Source"
    }
  }

  private func cell(_ field: ExportField, _ row: ExportRow) -> String {
    let sample = row.sample
    let one = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
    return switch field {
    case .weight: unit.format(sample.kilograms)
    case .trend: row.trendKilograms.map(unit.format) ?? "–"
    case .bodyWeightChange:
      goal.map { BodyWeightPercent.format($0.bodyWeightChangePercent(at: sample.kilograms)) } ?? "–"
    case .bodyFat: sample.bodyFatPercent.map { "\($0.formatted(one))%" } ?? "–"
    case .leanMass: sample.leanKilograms.map(unit.format) ?? "–"
    case .bmi: sample.bmi.map { $0.formatted(one) } ?? "–"
    case .pregnancyWeek:
      pregnancies.containing(sample.date).map { "\($0.weekNumber(at: sample.date))" } ?? "–"
    case .source: sample.sourceName
    }
  }
}
