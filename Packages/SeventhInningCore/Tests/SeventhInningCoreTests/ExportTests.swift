// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class ExportTests: XCTestCase {
  private let utc = TimeZone(identifier: "UTC")!
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()
  private let day0 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01 00:00 UTC

  private func date(_ day: Double, hour: Double = 7) -> Date {
    day0.addingTimeInterval(day * 86_400 + hour * 3_600)
  }

  func testRowsFallInTheRangeWithTheirTrend() {
    let samples = [
      WeightSample(date: date(2), kilograms: 99),
      WeightSample(date: date(0), kilograms: 100),
      WeightSample(date: date(1), kilograms: 99.5),
    ]
    let trend = [DataPoint(date: date(1, hour: 0), value: 99.8)]
    let rows = Export.rows(
      samples: samples, trend: trend, from: date(1, hour: 0), to: date(2, hour: 0),
      calendar: calendar)
    XCTAssertEqual(rows.map(\.sample.kilograms), [99.5])
    XCTAssertEqual(rows.first?.trendKilograms, 99.8)
    XCTAssertEqual(
      Export.rows(samples: samples, trend: [], from: nil, to: nil, calendar: calendar)
        .map(\.sample.kilograms), [100, 99.5, 99])
  }

  func testWeighInsCSV() {
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 80)
    let rows = [
      ExportRow(
        sample: WeightSample(
          date: date(0, hour: 6.5), kilograms: 94.2, bodyFatPercent: 28.44, bmi: 29.1,
          sourceName: "Scale, Inc"),
        trendKilograms: 94.6),
      ExportRow(sample: WeightSample(date: date(1), kilograms: 94), trendKilograms: nil),
    ]
    // Columns come out in a fixed order, whatever order they're picked in.
    let csv = Export.weighInsCSV(
      rows, fields: [.source, .bodyFat, .weight, .trend, .bodyWeightChange], goal: goal,
      unit: .kilograms, timeZone: utc)
    XCTAssertEqual(
      csv,
      """
      Date,Time,Weight (kg),Trend weight (kg),Body weight change (%),Body fat (%),Source
      2026-01-01,06:30,94.2,94.6,-5.8,28.4,"Scale, Inc"
      2026-01-02,07:00,94.0,,-6.0,,

      """)
  }

  func testWeighInsCSVInPounds() {
    let rows = [
      ExportRow(
        sample: WeightSample(date: date(0), kilograms: 100 * WeightUnit.kilogramsPerPound),
        trendKilograms: nil)
    ]
    let csv = Export.weighInsCSV(rows, fields: [.weight], goal: nil, unit: .pounds, timeZone: utc)
    XCTAssertEqual(csv, "Date,Time,Weight (lb)\n2026-01-01,07:00,100.0\n")
  }

  func testMilestonesCSV() {
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 80)
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.2 * Double($0))
    }
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(29), calendar: calendar)
    let csv = Export.milestonesCSV(
      analysis.milestones, goal: goal, unit: .kilograms, timeZone: utc)
    let lines = csv.split(separator: "\n")
    XCTAssertEqual(
      lines.first, "Milestone,Weight (kg),Body weight change (%),Reached,Forecast")
    XCTAssertEqual(lines.count, analysis.milestones.count + 1)
    // 10% of the way to an 80 kg goal from 100 kg is 98 kg, 2% of body weight.
    XCTAssertTrue(lines[1].contains(",98.0,-2.0,2026-"))
  }

  func testPregnancyWeekColumn() {
    let pregnancy = Pregnancy(
      dueDate: date(40 * 7 - 1), endDate: date(275), prePregnancyKilograms: 60,
      heightSquared: nil)
    let rows = [
      ExportRow(sample: WeightSample(date: date(24 * 7), kilograms: 66), trendKilograms: nil),
      ExportRow(sample: WeightSample(date: date(400), kilograms: 61), trendKilograms: nil),
    ]
    let csv = Export.weighInsCSV(
      rows, fields: [.weight, .pregnancyWeek], goal: nil, unit: .kilograms,
      pregnancies: [pregnancy], timeZone: utc)
    let lines = csv.split(separator: "\n", omittingEmptySubsequences: false)
    XCTAssertEqual(lines[0], "Date,Time,Weight (kg),Pregnancy week")
    XCTAssertTrue(lines[1].hasSuffix(",66.0,24"), String(lines[1]))
    XCTAssertTrue(lines[2].hasSuffix(",61.0,"), String(lines[2]))
  }

  func testEscape() {
    XCTAssertEqual(Export.escape("plain"), "plain")
    XCTAssertEqual(Export.escape("a \"b\""), "\"a \"\"b\"\"\"")
  }
}
