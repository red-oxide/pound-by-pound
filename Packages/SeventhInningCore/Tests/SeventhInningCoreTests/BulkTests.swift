// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class BulkTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()
  private let day0 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01 00:00 UTC

  private func date(_ day: Int) -> Date { day0.addingTimeInterval(Double(day) * 86_400 + 25_200) }

  private func pace(kilogramsPerDay: Double, bulk: BulkExperience = .newer) -> BulkPace? {
    let goal = Goal(startDate: day0, startKilograms: 80, targetKilograms: 86, bulk: bulk)
    let samples = (0..<70).map {
      WeightSample(date: date($0), kilograms: 80 + kilogramsPerDay * Double($0))
    }
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(69), calendar: calendar)
    return analysis.bulkPace(goal: goal)
  }

  func testPaceAgainstTheRecommendedRange() throws {
    // 0.3 kg a week on 80 kg is 0.375% a week: on pace for a newer lifter.
    let onPace = try XCTUnwrap(pace(kilogramsPerDay: 0.3 / 7))
    XCTAssertEqual(onPace.weeklyPercent, 0.375, accuracy: 0.02)
    XCTAssertEqual(onPace.verdict, .onPace)
    XCTAssertEqual(pace(kilogramsPerDay: 0.6 / 7)?.verdict, .fast)
    XCTAssertEqual(pace(kilogramsPerDay: 0.05 / 7)?.verdict, .slow)
    // The same 0.375% is too fast for an experienced lifter.
    XCTAssertEqual(pace(kilogramsPerDay: 0.3 / 7, bulk: .experienced)?.verdict, .fast)
  }

  func testOrdinaryGoalsHaveNoBulkPace() {
    let goal = Goal(startDate: day0, startKilograms: 80, targetKilograms: 86)
    let samples = (0..<40).map { WeightSample(date: date($0), kilograms: 80 + 0.04 * Double($0)) }
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(39), calendar: calendar)
    XCTAssertNil(analysis.bulkPace(goal: goal))
    XCTAssertNil(goal.bulkRange(atWeeks: 4))
  }

  func testBulkRangeAndTargetDateCheck() throws {
    let goal = Goal(
      startDate: day0, startKilograms: 80, targetKilograms: 84,
      targetDate: day0.addingTimeInterval(10 * 7 * 86_400), bulk: .newer)
    let range = try XCTUnwrap(goal.bulkRange(atWeeks: 10))
    XCTAssertEqual(range.lowerBound, 82, accuracy: 1e-9)
    XCTAssertEqual(range.upperBound, 84, accuracy: 1e-9)
    // 4 kg in 10 weeks on 80 kg is 0.5% a week: right at the limit, so no warning.
    XCTAssertTrue(GoalCheck.checks(for: goal).isEmpty)
    var faster = goal
    faster.targetKilograms = 86
    guard case .fastBulk(let percent, let limit) = GoalCheck.checks(for: faster).first else {
      return XCTFail("expected a fast-bulk warning")
    }
    XCTAssertEqual(percent, 0.75, accuracy: 1e-9)
    XCTAssertEqual(limit, 0.5)
  }

  func testOldGoalsStillDecode() throws {
    let goal = Goal(startDate: day0, startKilograms: 80, targetKilograms: 70)
    var json = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(goal)) as? [String: Any])
    json["bulk"] = nil
    let decoded = try JSONDecoder().decode(
      Goal.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertNil(decoded.bulk)
  }
}
