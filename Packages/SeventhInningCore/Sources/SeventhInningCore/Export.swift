// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// A column that can go in an export.
public enum ExportField: String, CaseIterable, Identifiable, Sendable {
  case weight
  case trend
  case bodyWeightChange
  case bodyFat
  case leanMass
  case bmi
  case pregnancyWeek
  case source

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .weight: "Weight"
    case .trend: "Trend weight"
    case .bodyWeightChange: "Body weight change"
    case .bodyFat: "Body fat"
    case .leanMass: "Lean mass"
    case .bmi: "BMI"
    case .pregnancyWeek: "Pregnancy week"
    case .source: "Source"
    }
  }

  func header(unit: WeightUnit) -> String {
    switch self {
    case .weight, .trend, .leanMass: "\(title) (\(unit.symbol))"
    case .bodyWeightChange, .bodyFat: "\(title) (%)"
    case .bmi, .pregnancyWeek, .source: title
    }
  }
}

/// One weigh-in in an export, with the trend weight for its day.
public struct ExportRow: Equatable, Sendable {
  public let sample: WeightSample
  public let trendKilograms: Double?
}

/// Builds the data for exports: which weigh-ins fall in a range, and CSV files.
public enum Export {
  /// The weigh-ins from `from` (inclusive) to `to` (exclusive), oldest first, each with
  /// its day's trend weight.
  public static func rows(
    samples: [WeightSample], trend: [DataPoint], from: Date?, to: Date?,
    calendar: Calendar = .current
  ) -> [ExportRow] {
    var trendByDay: [Date: Double] = [:]
    for point in trend { trendByDay[calendar.startOfDay(for: point.date)] = point.value }
    return
      samples
      .filter { sample in
        (from.map { sample.date >= $0 } ?? true) && (to.map { sample.date < $0 } ?? true)
      }
      .sorted { $0.date < $1.date }
      .map {
        ExportRow(sample: $0, trendKilograms: trendByDay[calendar.startOfDay(for: $0.date)])
      }
  }

  /// A CSV of the rows with the chosen columns, after Date and Time. Weights are in
  /// `unit`; numbers use a plain "." so any spreadsheet reads them.
  public static func weighInsCSV(
    _ rows: [ExportRow], fields: [ExportField], goal: Goal?, unit: WeightUnit,
    pregnancies: [Pregnancy] = [], timeZone: TimeZone = .current
  ) -> String {
    let fields = ExportField.allCases.filter(fields.contains)
    var lines = [(["Date", "Time"] + fields.map { $0.header(unit: unit) }).map(escape)]
    for row in rows {
      let sample = row.sample
      var cells = [day(sample.date, timeZone), time(sample.date, timeZone)]
      for field in fields {
        let cell: String =
          switch field {
          case .weight: number(unit.fromKilograms(sample.kilograms))
          case .trend: row.trendKilograms.map { number(unit.fromKilograms($0)) } ?? ""
          case .bodyWeightChange:
            goal.map { number($0.bodyWeightChangePercent(at: sample.kilograms)) } ?? ""
          case .bodyFat: sample.bodyFatPercent.map { number($0) } ?? ""
          case .leanMass: sample.leanKilograms.map { number(unit.fromKilograms($0)) } ?? ""
          case .bmi: sample.bmi.map { number($0) } ?? ""
          case .pregnancyWeek:
            pregnancies.containing(sample.date).map { "\($0.weekNumber(at: sample.date))" } ?? ""
          case .source: sample.sourceName
          }
        cells.append(cell)
      }
      lines.append(cells.map(escape))
    }
    return lines.map { $0.joined(separator: ",") }.joined(separator: "\n") + "\n"
  }

  /// A CSV of the milestones: what each is, its weight and body weight change, and when
  /// it was reached or is forecast.
  public static func milestonesCSV(
    _ milestones: [Milestone], goal: Goal, unit: WeightUnit, timeZone: TimeZone = .current
  ) -> String {
    var lines = [
      [
        "Milestone", "Weight (\(unit.symbol))", "Body weight change (%)", "Reached",
        "Forecast",
      ]
    ]
    for milestone in milestones {
      lines.append(
        [
          milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit),
          number(unit.fromKilograms(milestone.targetKilograms)),
          number(goal.bodyWeightChangePercent(at: milestone.targetKilograms)),
          milestone.reachedOn.map { day($0, timeZone) } ?? "",
          milestone.projectedOn.map { day($0, timeZone) } ?? "",
        ].map(escape))
    }
    return lines.map { $0.joined(separator: ",") }.joined(separator: "\n") + "\n"
  }

  static func number(_ value: Double) -> String {
    String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  private static func day(_ date: Date, _ timeZone: TimeZone) -> String {
    format(date, "yyyy-MM-dd", timeZone)
  }

  private static func time(_ date: Date, _ timeZone: TimeZone) -> String {
    format(date, "HH:mm", timeZone)
  }

  private static func format(_ date: Date, _ pattern: String, _ timeZone: TimeZone) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = timeZone
    formatter.dateFormat = pattern
    return formatter.string(from: date)
  }

  /// Quotes a cell that holds a comma, quote or line break.
  static func escape(_ cell: String) -> String {
    guard cell.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return cell }
    return "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }
}
