// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class PregnancyTests: XCTestCase {
  private let due = Date(timeIntervalSince1970: 1_790_000_000)
  private let week = 7 * 86_400.0

  private func pregnancy(
    kilograms: Double = 65, heightSquared: Double? = 1.65 * 1.65, twins: Bool = false
  )
    -> Pregnancy
  {
    Pregnancy(
      dueDate: due, prePregnancyKilograms: kilograms, heightSquared: heightSquared, twins: twins)
  }

  private func date(atWeek weeks: Double) -> Date {
    due.addingTimeInterval((weeks - 40) * week)
  }

  func testWeeksAndTrimesters() {
    let p = pregnancy()
    XCTAssertEqual(p.weeks(at: date(atWeek: 24.5)), 24.5, accuracy: 1e-9)
    XCTAssertEqual(p.weekNumber(at: date(atWeek: 24.5)), 24)
    XCTAssertEqual(p.trimester(at: date(atWeek: 10)), 1)
    XCTAssertEqual(p.trimester(at: date(atWeek: 20)), 2)
    XCTAssertEqual(p.trimester(at: date(atWeek: 30)), 3)
    XCTAssertTrue(p.contains(date(atWeek: 1)))
    XCTAssertFalse(p.contains(date(atWeek: -1)))
  }

  func testCategoryAndTotals() {
    // 65 kg at 1.65 m is a BMI of about 23.9.
    XCTAssertEqual(pregnancy().category, .healthy)
    XCTAssertEqual(pregnancy().recommendedTotal, 11.5...16)
    XCTAssertEqual(pregnancy(kilograms: 85).recommendedTotal, 5...9)
    XCTAssertEqual(pregnancy(twins: true).recommendedTotal, 16.8...24.5)
    XCTAssertNil(pregnancy(kilograms: 48, twins: true).recommendedTotal)
    XCTAssertNil(pregnancy(heightSquared: nil).recommendedTotal)
  }

  func testRecommendedGainByWeek() throws {
    let p = pregnancy()
    let start = try XCTUnwrap(p.recommendedGain(at: date(atWeek: 0)))
    XCTAssertEqual(start.lowerBound, 0, accuracy: 1e-9)
    XCTAssertEqual(start.upperBound, 0, accuracy: 1e-9)
    let thirteen = try XCTUnwrap(p.recommendedGain(at: date(atWeek: 13)))
    XCTAssertEqual(thirteen.lowerBound, 0.5, accuracy: 1e-9)
    XCTAssertEqual(thirteen.upperBound, 2, accuracy: 1e-9)
    let term = try XCTUnwrap(p.recommendedGain(at: date(atWeek: 40)))
    XCTAssertEqual(term.lowerBound, 11.5, accuracy: 1e-9)
    XCTAssertEqual(term.upperBound, 16, accuracy: 1e-9)
    // Past the due date it stays at the full-term range.
    XCTAssertEqual(p.recommendedGain(at: date(atWeek: 41)), term)
    // About 0.4–0.5 kg a week through the second and third trimesters, as advised.
    let rateLow = (term.lowerBound - thirteen.lowerBound) / 27
    let rateHigh = (term.upperBound - thirteen.upperBound) / 27
    XCTAssertEqual(rateLow, 0.41, accuracy: 0.01)
    XCTAssertEqual(rateHigh, 0.52, accuracy: 0.01)
  }

  func testStatus() {
    let p = pregnancy()
    // At 26.5 weeks the range is 6–9 kg.
    XCTAssertEqual(p.status(kilograms: 65 + 4, at: date(atWeek: 26.5)), .below)
    XCTAssertEqual(p.status(kilograms: 65 + 7, at: date(atWeek: 26.5)), .within)
    XCTAssertEqual(p.status(kilograms: 65 + 10, at: date(atWeek: 26.5)), .above)
  }

  func testFindingTheOneADateFallsIn() {
    var ended = pregnancy()
    ended.endDate = date(atWeek: 39)
    let list = [ended]
    XCTAssertEqual(list.containing(date(atWeek: 20))?.id, ended.id)
    XCTAssertNil(list.containing(date(atWeek: 45)))
    XCTAssertNil(list.active)
  }

  func testWeeklySummaryAndSnapshot() throws {
    let p = pregnancy()
    let now = date(atWeek: 26.5)
    let samples = (0..<14).map { day in
      WeightSample(
        date: now.addingTimeInterval(Double(day - 13) * 86_400), kilograms: 72)
    }
    let analysis = WeightAnalysis(samples: samples, goal: nil, now: now)
    let summary = try XCTUnwrap(
      WeeklySummary.make(pregnancy: p, analysis: analysis, unit: .kilograms, now: now))
    XCTAssertTrue(summary.body.hasPrefix("Week 26 · +"), summary.body)
    XCTAssertTrue(summary.body.contains("Recommended by now: 6.0 to 9.0 kg."), summary.body)

    let snapshot = try XCTUnwrap(
      ProgressSnapshot(pregnancy: p, goal: nil, analysis: analysis, unit: .kilograms, now: now))
    XCTAssertEqual(snapshot.pregnancy?.week, 26)
    XCTAssertEqual(snapshot.pregnancy?.recommendedLow ?? 0, 6, accuracy: 1e-9)
    // Older snapshots without a pregnancy still decode.
    let old = try JSONEncoder().encode(snapshot)
    var json = try XCTUnwrap(JSONSerialization.jsonObject(with: old) as? [String: Any])
    json["pregnancy"] = nil
    let decoded = try JSONDecoder().decode(
      ProgressSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
    XCTAssertNil(decoded.pregnancy)
  }
}
