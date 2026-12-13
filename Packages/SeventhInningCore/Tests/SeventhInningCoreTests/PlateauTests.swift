// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class PlateauTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()
  private let day0 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01 00:00 UTC

  private func date(_ day: Int) -> Date { day0.addingTimeInterval(Double(day) * 86_400 + 25_200) }

  /// Losing 0.15 kg a day for `losing` days, then flat for `flat` days.
  private func analysis(losing: Int, flat: Int, goal: Goal) -> (WeightAnalysis, Date) {
    var samples: [WeightSample] = []
    for day in 0..<(losing + flat) {
      let kilograms = 100 - 0.15 * Double(min(day, losing))
      samples.append(WeightSample(date: date(day), kilograms: kilograms))
    }
    let now = date(losing + flat - 1)
    return (WeightAnalysis(samples: samples, goal: goal, now: now, calendar: calendar), now)
  }

  private let goal = Goal(
    startDate: Date(timeIntervalSince1970: 1_767_225_600), startKilograms: 100,
    targetKilograms: 80)

  func testFlatForFiveWeeksIsAPlateau() {
    // Medium smoothing settles within about 3 weeks of the scale going flat.
    let (analysis, now) = analysis(losing: 40, flat: 70, goal: goal)
    let plateau = analysis.plateau(goal: goal, now: now)
    XCTAssertNotNil(plateau)
    XCTAssertGreaterThanOrEqual(plateau?.days ?? 0, 35)
    XCTAssertLessThan(abs(plateau?.changeKilograms ?? 1), 0.25)
  }

  func testSteadyLossIsNotAPlateau() {
    let (analysis, now) = analysis(losing: 80, flat: 0, goal: goal)
    XCTAssertNil(analysis.plateau(goal: goal, now: now))
  }

  func testOldDataIsNotAPlateau() {
    let (analysis, now) = analysis(losing: 40, flat: 70, goal: goal)
    XCTAssertNil(analysis.plateau(goal: goal, now: now.addingTimeInterval(10 * 86_400)))
  }

  func testWeeklySummary() {
    let (analysis, now) = analysis(losing: 60, flat: 0, goal: goal)
    let summary = WeeklySummary.make(goal: goal, analysis: analysis, unit: .kilograms, now: now)
    XCTAssertEqual(summary?.title, "Your week")
    // About 1 kg a week, a little less while the trend catches up.
    let body = summary?.body ?? ""
    XCTAssertTrue(body.hasPrefix("-1.") || body.hasPrefix("−1."), body)
    XCTAssertTrue(body.contains(" kg this week"), body)
    XCTAssertTrue(summary?.body.contains("this week · −") ?? false)
    XCTAssertTrue(summary?.body.contains("body weight since you started.") ?? false)
  }
}
