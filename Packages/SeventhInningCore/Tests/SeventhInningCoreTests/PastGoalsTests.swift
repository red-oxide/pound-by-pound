// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class PastGoalsTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()
  private let day0 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01 00:00 UTC

  private func date(_ day: Int) -> Date { day0.addingTimeInterval(Double(day) * 86_400 + 25_200) }

  func testRecordKeepsHowItWent() throws {
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 95)
    let samples = (0..<60).map {
      WeightSample(date: date($0), kilograms: 100 - 0.15 * Double($0))
    }
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(59), calendar: calendar)
    let record = try XCTUnwrap(
      GoalRecord(goal: goal, analysis: analysis, unit: .kilograms, endedOn: date(59)))
    XCTAssertTrue(record.reached)
    XCTAssertEqual(record.milestones.count, analysis.milestones.count)
    XCTAssertTrue(record.milestones.allSatisfy { $0.reachedOn != nil })
    // Counted to the day the goal was reached, not the day it was put away.
    XCTAssertLessThan(record.days, 59)
    XCTAssertLessThan(record.changeKilograms ?? 0, -5)

    let decoded = try JSONDecoder().decode(
      GoalRecord.self, from: JSONEncoder().encode(record))
    XCTAssertEqual(decoded, record)
  }

  func testNoRecordWithoutWeighIns() {
    let goal = Goal(startDate: date(10), startKilograms: 100, targetKilograms: 90)
    let samples = [WeightSample(date: date(0), kilograms: 100)]
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(12), calendar: calendar)
    XCTAssertNil(GoalRecord(goal: goal, analysis: analysis, unit: .kilograms))
  }
}
