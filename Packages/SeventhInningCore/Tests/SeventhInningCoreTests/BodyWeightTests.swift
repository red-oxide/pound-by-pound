// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class BodyWeightTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()

  private let day0 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01 00:00 UTC

  private func date(_ day: Double) -> Date { day0.addingTimeInterval(day * 86_400 + 7 * 3_600) }

  func testBodyWeightPercent() {
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 80)
    XCTAssertEqual(goal.bodyWeightChangePercent(at: 94.2), -5.8, accuracy: 1e-9)
    XCTAssertEqual(goal.bodyWeightChangeText(at: 94.2), "−5.8% body weight")
    XCTAssertEqual(BodyWeightPercent.format(1.24), "+1.2%")
    XCTAssertEqual(BodyWeightPercent.format(0.01), "0%")
  }

  func testBMICrossingsOnTheWayDown() {
    // Height² 3 m²: 90 kg is BMI 30 and 75 kg is BMI 25. Losing 0.15 kg a day.
    let samples = (0..<60).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.15 * Double($0))
    }
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 72)
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, now: date(59), calendar: calendar)
    let scale = BMIScale(kilograms: 90, bmi: 30)!
    let crossings = analysis.bmiCrossings(goal: goal, scale: scale)

    XCTAssertEqual(crossings.map(\.from), [.obesity1, .overweight])
    XCTAssertEqual(crossings.map(\.to), [.overweight, .healthy])
    let dates = crossings.compactMap(\.projectedOn)
    XCTAssertEqual(dates.count, 2)
    XCTAssertLessThan(dates[0], dates[1])
    XCTAssertGreaterThan(dates[0], date(59))
    // Just under each boundary is the new category.
    XCTAssertEqual(BMICategory(bmi: scale.bmi(at: crossings[0].kilograms)), .overweight)
    XCTAssertEqual(BMICategory(bmi: scale.bmi(at: crossings[1].kilograms)), .healthy)
  }

  func testNoCrossingsPastTheGoal() {
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 95 - 0.1 * Double($0))
    }
    // Goal 80 kg stays inside overweight (75 to 90 kg).
    let goal = Goal(startDate: day0, startKilograms: 95, targetKilograms: 80)
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(29), calendar: calendar)
    let crossings = analysis.bmiCrossings(goal: goal, scale: BMIScale(kilograms: 90, bmi: 30)!)
    XCTAssertEqual(crossings.map(\.to), [.overweight])
  }
}
