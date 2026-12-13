// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class LaunchTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()

  private let today = Date(timeIntervalSince1970: 1_781_352_000)  // 2026-06-13 12:00 UTC

  func testSampleDataIsStableAndEndsToday() {
    let a = SampleData.samples(endingOn: today, calendar: calendar)
    let b = SampleData.samples(endingOn: today, calendar: calendar)
    XCTAssertEqual(a.map(\.kilograms), b.map(\.kilograms))
    XCTAssertGreaterThan(a.count, 110)
    XCTAssertLessThan(a.count, SampleData.days)
    XCTAssertEqual(
      calendar.startOfDay(for: a.last!.date), calendar.startOfDay(for: today))
    XCTAssertTrue(zip(a, a.dropFirst()).allSatisfy { $0.date < $1.date })
    XCTAssertTrue(a.allSatisfy { $0.bodyFatPercent != nil && $0.leanKilograms != nil })
  }

  func testSampleDataShowsEveryPartOfTheApp() throws {
    let samples = SampleData.samples(endingOn: today, calendar: calendar)
    let goal = SampleData.goal(for: samples, calendar: calendar)!
    XCTAssertTrue(goal.isLoss)
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, model: .slowing, projectionWindowDays: 56, now: today,
      calendar: calendar)
    // Some milestones behind, some ahead with dates, and a goal date.
    XCTAssertTrue(analysis.milestones.contains { $0.isReached })
    XCTAssertTrue(analysis.milestones.contains { !$0.isReached && $0.projectedOn != nil })
    XCTAssertNotNil(analysis.milestones.last?.projectedOn)
    let scale = try XCTUnwrap(BMIScale(samples: samples))
    let crossings = analysis.bmiCrossings(goal: goal, scale: scale)
    XCTAssertEqual(crossings.map(\.to), [.healthy])
    XCTAssertNotNil(crossings.first?.projectedOn)
    XCTAssertTrue(GoalCheck.checks(for: goal, heightSquared: SampleData.heightSquared).isEmpty)
  }

  func testFastPaceIsFlagged() {
    let start = today
    let lb = WeightUnit.kilogramsPerPound
    func goal(losing pounds: Double, inWeeks weeks: Double, from startPounds: Double = 180)
      -> Goal
    {
      Goal(
        startDate: start, startKilograms: startPounds * lb,
        targetKilograms: (startPounds - pounds) * lb,
        targetDate: start.addingTimeInterval(weeks * 7 * 86_400))
    }
    // 1.5 lb a week is fine; 3 lb a week isn't.
    XCTAssertTrue(GoalCheck.checks(for: goal(losing: 15, inWeeks: 10)).isEmpty)
    guard
      case .fastPace(let pace, let limit) = GoalCheck.checks(for: goal(losing: 30, inWeeks: 10))
        .first
    else { return XCTFail("expected a fast-pace warning") }
    XCTAssertEqual(pace / lb, 3, accuracy: 1e-9)
    XCTAssertEqual(limit / lb, 2, accuracy: 1e-9)
    // At 300 lb the limit is 1% a week: 2.5 lb a week is fine.
    XCTAssertTrue(GoalCheck.checks(for: goal(losing: 25, inWeeks: 10, from: 300)).isEmpty)
    // No target date, no pace warning.
    XCTAssertTrue(
      GoalCheck.checks(for: Goal(startDate: start, startKilograms: 90, targetKilograms: 60))
        .isEmpty)
  }

  func testGoalBelowHealthyBMIIsFlagged() {
    let goal = Goal(startDate: today, startKilograms: 70, targetKilograms: 55)
    // 1.78 m: 55 kg is a BMI of about 17.4.
    let checks = GoalCheck.checks(for: goal, heightSquared: 1.78 * 1.78)
    guard case .belowHealthyBMI(let bmi) = checks.first else { return XCTFail() }
    XCTAssertEqual(bmi, 55 / (1.78 * 1.78), accuracy: 1e-9)
    XCTAssertTrue(GoalCheck.checks(for: goal, heightSquared: nil).isEmpty)
  }
}
