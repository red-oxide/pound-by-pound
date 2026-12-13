// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation
import SeventhInningCore

/// Which dates an export covers.
enum ExportRange: Hashable, CaseIterable, Identifiable {
  case all
  case sinceStart
  case last30
  case last90
  case thisYear
  case custom

  var id: Self { self }

  var title: String {
    switch self {
    case .all: "All weigh-ins"
    case .sinceStart: "Since goal start"
    case .last30: "Last 30 days"
    case .last90: "Last 90 days"
    case .thisYear: "This year"
    case .custom: "Custom"
    }
  }
}

/// Everything the export screen lets you pick.
struct ExportOptions {
  var range = ExportRange.sinceStart
  var customFrom = Calendar.current.date(byAdding: .month, value: -3, to: .now)!
  var customTo = Date.now

  var pdf = true
  var csv = false

  // In the PDF report.
  var summary = true
  var milestones = true
  var charts: Set<BodyMetric> = [.weight]
  var showTrend = true
  var showGoalLine = true
  var table = true

  // Columns in the table and the CSV.
  var fields: Set<ExportField> = [.weight, .trend, .bodyWeightChange, .bodyFat]

  var hasSomething: Bool {
    (pdf && (summary || milestones || !charts.isEmpty || table)) || csv
  }

  /// Start (inclusive) and end (exclusive), nil for open-ended.
  func bounds(goal: Goal?, calendar: Calendar = .current) -> (from: Date?, to: Date?) {
    let today = calendar.startOfDay(for: .now)
    switch range {
    case .all:
      return (nil, nil)
    case .sinceStart:
      return (goal.map { calendar.startOfDay(for: $0.startDate) }, nil)
    case .last30:
      return (calendar.date(byAdding: .day, value: -29, to: today), nil)
    case .last90:
      return (calendar.date(byAdding: .day, value: -89, to: today), nil)
    case .thisYear:
      return (calendar.dateInterval(of: .year, for: .now)?.start, nil)
    case .custom:
      let from = calendar.startOfDay(for: min(customFrom, customTo))
      let to = calendar.date(
        byAdding: .day, value: 1, to: calendar.startOfDay(for: max(customFrom, customTo)))
      return (from, to)
    }
  }
}
