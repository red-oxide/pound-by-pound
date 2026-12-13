// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import XCTest

@testable import SeventhInningCore

final class AnalysisTests: XCTestCase {
  private var calendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }()

  private let day0 = Date(timeIntervalSince1970: 1_767_225_600)  // 2026-01-01 00:00 UTC

  private func date(_ day: Double, hour: Double = 7) -> Date {
    day0.addingTimeInterval(day * 86_400 + hour * 3_600)
  }

  private func assertWeights(
    _ ms: [Milestone], _ expected: [Double], file: StaticString = #filePath, line: UInt = #line
  ) {
    XCTAssertEqual(ms.count, expected.count, file: file, line: line)
    for (m, e) in zip(ms, expected) {
      XCTAssertEqual(m.targetKilograms, e, accuracy: 1e-9, file: file, line: line)
    }
  }

  func testUnitConversionRoundTrips() {
    XCTAssertEqual(
      WeightUnit.pounds.fromKilograms(WeightUnit.pounds.toKilograms(200)), 200, accuracy: 1e-9)
    XCTAssertEqual(WeightUnit.pounds.toKilograms(1), 0.45359237, accuracy: 1e-12)
  }

  func testEarliestReadingPerDayWins() {
    let samples = [
      WeightSample(date: date(0, hour: 20), kilograms: 91),
      WeightSample(date: date(0, hour: 6), kilograms: 90),
      WeightSample(date: date(1, hour: 6), kilograms: 89.5),
    ]
    let daily = DailyValues.earliestPerDay(samples, calendar: calendar)
    XCTAssertEqual(daily.map(\.value), [90, 89.5])
  }

  func testOtherMetricsSkipReadingsWithoutThem() {
    let samples = [
      WeightSample(date: date(0, hour: 6), kilograms: 90),
      WeightSample(
        date: date(0, hour: 7), kilograms: 90.2, bodyFatPercent: 24, leanKilograms: 68.5),
      WeightSample(
        date: date(1, hour: 6), kilograms: 89.8, bodyFatPercent: 23.8, leanKilograms: 68.4,
        bmi: 27.1),
    ]
    XCTAssertEqual(
      DailyValues.earliestPerDay(samples, metric: .bodyFat, calendar: calendar).map(\.value),
      [24, 23.8])
    XCTAssertEqual(
      DailyValues.earliestPerDay(samples, metric: .leanMass, calendar: calendar).map(\.value),
      [68.5, 68.4])
    XCTAssertEqual(
      DailyValues.earliestPerDay(samples, metric: .bmi, calendar: calendar).map(\.value), [27.1])
  }

  func testTrendOfConstantWeightIsFlat() {
    let points = (0..<10).map { DataPoint(date: date(Double($0)), value: 80) }
    XCTAssertTrue(Trend.smoothed(points).allSatisfy { abs($0.value - 80) < 1e-9 })
  }

  func testTrendMovesTenPercentAfterOneDay() {
    let points = [DataPoint(date: date(0), value: 80), DataPoint(date: date(1), value: 90)]
    XCTAssertEqual(Trend.smoothed(points).last!.value, 81, accuracy: 1e-9)
  }

  func testProjectionRecoversLinearSlope() throws {
    // Losing 0.1 kg/day from 100 kg.
    let points = (0..<21).map { DataPoint(date: date(Double($0)), value: 100 - 0.1 * Double($0)) }
    let projection = try XCTUnwrap(Projection.fit(points, windowDays: 28))
    XCTAssertEqual(projection.kilogramsPerDay, -0.1, accuracy: 1e-9)
    XCTAssertEqual(projection.anchorKilograms, 98, accuracy: 1e-9)
    let hit = try XCTUnwrap(projection.date(reaching: 95))
    XCTAssertEqual(hit.timeIntervalSince(date(20)) / 86_400, 30, accuracy: 1e-6)
    XCTAssertNil(projection.date(reaching: 105), "Moving away from a higher weight")
  }

  func testProjectionNeedsAWeekOfData() {
    let points = (0..<4).map { DataPoint(date: date(Double($0)), value: 100 - Double($0)) }
    XCTAssertNil(Projection.fit(points))
  }

  func testProgressMilestoneTargets() {
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [25, 50, 100])
    let ms = Milestones.build(goal: goal, readings: [], projection: nil, calendar: calendar)
    assertWeights(ms, [95, 90, 80])
    XCTAssertEqual(ms.last?.kind, .goal)
  }

  func testBodyWeightMilestonesStopAtGoal() {
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 88, milestoneMode: .bodyWeight,
      milestonePercents: [5, 10, 15])
    let ms = Milestones.build(goal: goal, readings: [], projection: nil, calendar: calendar)
    assertWeights(ms, [95, 90, 88])
  }

  func testGainGoalMilestones() {
    let goal = Goal(
      startDate: day0, startKilograms: 60, targetKilograms: 66, milestoneMode: .bodyWeight,
      milestonePercents: [5])
    let ms = Milestones.build(goal: goal, readings: [], projection: nil, calendar: calendar)
    XCTAssertEqual(ms.map(\.targetKilograms)[0], 63, accuracy: 1e-9)
  }

  func testReachedAndProjectedMilestones() throws {
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.2 * Double($0))
    }
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [10, 50])
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: .scale, now: date(30), calendar: calendar)

    let ten = analysis.milestones[0]  // 98 kg
    XCTAssertTrue(ten.isReached)
    XCTAssertNil(ten.projectedOn)

    let half = analysis.milestones[1]  // 90 kg, not reached yet
    XCTAssertFalse(half.isReached)
    let projected = try XCTUnwrap(half.projectedOn)
    // Last reading 94.2 kg on day 29, losing 0.2/day → 90 kg 21 days later.
    XCTAssertEqual(projected.timeIntervalSince(date(29)) / 86_400, 21, accuracy: 1e-6)
    XCTAssertEqual(analysis.nextMilestone?.id, half.id)
  }

  func testScheduleAheadOrBehind() throws {
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.2 * Double($0))
    }
    // Goal hit projected on day 29 + 71 = day 100; target day 90 → 10 days behind.
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 80, targetDate: date(90))
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: .scale, now: date(30), calendar: calendar)
    let schedule = try XCTUnwrap(analysis.schedule)
    XCTAssertEqual(try XCTUnwrap(schedule.daysAhead), -10, accuracy: 1e-6)
    XCTAssertLessThan(schedule.requiredKilogramsPerWeek, 0)
  }

  func testCompositionSplitsFatAndLean() throws {
    let samples = [
      WeightSample(date: date(0), kilograms: 100, leanKilograms: 70),
      WeightSample(date: date(10), kilograms: 99),
      WeightSample(date: date(30), kilograms: 95, leanKilograms: 69),
    ]
    let change = try XCTUnwrap(CompositionChange.since(day0, in: samples, calendar: calendar))
    XCTAssertEqual(change.weightKilograms, -5, accuracy: 1e-9)
    XCTAssertEqual(change.leanKilograms, -1, accuracy: 1e-9)
    XCTAssertEqual(change.fatKilograms, -4, accuracy: 1e-9)
  }

  func testSnapshotProgressAndRemaining() throws {
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.2 * Double($0))
    }
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [10, 50])
    let analysis = WeightAnalysis(samples: samples, goal: goal, now: date(30), calendar: calendar)
    let snap = try XCTUnwrap(
      ProgressSnapshot(goal: goal, analysis: analysis, unit: .kilograms, now: date(30)))
    let current = try XCTUnwrap(analysis.currentKilograms)
    XCTAssertEqual(snap.progress, (100 - current) / 20, accuracy: 1e-9)
    XCTAssertEqual(snap.remainingKilograms, 80 - current, accuracy: 1e-9)
    XCTAssertEqual(snap.milestonesReached, 1)
    XCTAssertEqual(snap.milestonesTotal, 3)
    XCTAssertEqual(snap.nextMilestoneKilograms ?? 0, 90, accuracy: 1e-9)
  }

  func testScaleBasisReachesMilestonesOnTheFirstReading() throws {
    // Steady at 100 kg, then one light morning at 97.5 kg on day 10.
    var samples = (0..<10).map { WeightSample(date: date(Double($0)), kilograms: 100) }
    samples.append(WeightSample(date: date(10), kilograms: 97.5))
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [10])

    let byTrend = WeightAnalysis(
      samples: samples, goal: goal, basis: .trend, now: date(11), calendar: calendar)
    XCTAssertFalse(byTrend.milestones[0].isReached, "Trend only moves 10% toward one light reading")
    XCTAssertEqual(try XCTUnwrap(byTrend.currentKilograms), 99.75, accuracy: 1e-9)

    let byScale = WeightAnalysis(
      samples: samples, goal: goal, basis: .scale, now: date(11), calendar: calendar)
    XCTAssertEqual(byScale.milestones[0].reachedOn, date(10))
    XCTAssertEqual(try XCTUnwrap(byScale.currentKilograms), 97.5, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(byScale.trendKilograms), 99.75, accuracy: 1e-9)
  }

  func testEveryUnreachedMilestoneGetsADateByTrend() throws {
    // Losing 0.2 kg/day: the weigh-ins are at 94.2 kg on day 29, but the trend lags
    // at about 96, so the line is already past 95 kg while the trend isn't.
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.2 * Double($0))
    }
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [25, 50])
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: .trend, now: date(30), calendar: calendar)
    let trendNow = try XCTUnwrap(analysis.trendKilograms)
    XCTAssertGreaterThan(trendNow, 95)

    for milestone in analysis.milestones {
      XCTAssertFalse(milestone.isReached)
      let date = try XCTUnwrap(milestone.projectedOn, "\(milestone.id) has no date")
      XCTAssertGreaterThan(date, self.date(29))
    }
    // The trend crosses a milestone after the weigh-ins do.
    let line = try XCTUnwrap(analysis.projection?.date(reaching: 90))
    XCTAssertGreaterThan(try XCTUnwrap(analysis.milestones[1].projectedOn), line)
  }

  func testReadingDateWhenTheLineHasAlreadyPassed() throws {
    // Fitted at 98.5 kg on day 10, losing 0.1 kg/day.
    let losing = Projection(anchorDate: date(10), anchorKilograms: 98.5, kilogramsPerDay: -0.1)
    // Already past 99 kg: the next weigh-in should get there.
    XCTAssertEqual(losing.readingDate(reaching: 99, isLoss: true), date(11))
    // Still ahead: where the line crosses it.
    let ahead = try XCTUnwrap(losing.readingDate(reaching: 98, isLoss: true))
    XCTAssertEqual(ahead.timeIntervalSince(date(10)) / 86_400, 5, accuracy: 1e-6)
    // Heading away from the goal: no date.
    let gaining = Projection(anchorDate: date(10), anchorKilograms: 98.5, kilogramsPerDay: 0.1)
    XCTAssertNil(gaining.readingDate(reaching: 98, isLoss: true))
  }

  // MARK: Trend smoothing

  func testRollingAverageCoversTheLastSevenDays() {
    let points = (0..<10).map { DataPoint(date: date(Double($0)), value: Double($0)) }
    let averaged = Trend.rollingAverage(points)
    XCTAssertEqual(averaged.first?.value, 0)
    // Day 9 averages days 3 through 9.
    XCTAssertEqual(averaged.last?.value ?? 0, 6, accuracy: 1e-9)
  }

  func testLightSmoothingMovesTwentyPercentAfterOneDay() {
    let points = [DataPoint(date: date(0), value: 80), DataPoint(date: date(1), value: 90)]
    XCTAssertEqual(Trend.smoothed(points, smoothing: .light).last?.value ?? 0, 82, accuracy: 1e-9)
    XCTAssertEqual(Trend.smoothed(points, smoothing: .heavy).last?.value ?? 0, 80.5, accuracy: 1e-9)
  }

  func testSevenDayTrendStillGetsMilestoneDates() throws {
    let samples = (0..<30).map {
      WeightSample(date: date(Double($0)), kilograms: 100 - 0.2 * Double($0))
    }
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [50])
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: .trend, smoothing: .sevenDay, now: date(30),
      calendar: calendar)
    let line = try XCTUnwrap(analysis.projection?.date(reaching: 90))
    let byTrend = try XCTUnwrap(analysis.milestones[0].projectedOn)
    // A 7-day average of a straight decline lags it by about 3 days.
    XCTAssertEqual(byTrend.timeIntervalSince(line) / 86_400, 3, accuracy: 1.01)
  }

  // MARK: Forecast models

  func testWeightedLineMatchesAnExactLine() throws {
    let points = (0..<28).map { DataPoint(date: date(Double($0)), value: 100 - 0.1 * Double($0)) }
    let projection = try XCTUnwrap(Projection.fit(points, model: .weightedLine))
    XCTAssertEqual(projection.kilogramsPerDay, -0.1, accuracy: 1e-9)
    XCTAssertEqual(projection.anchorKilograms, 97.3, accuracy: 1e-9)
    XCTAssertEqual(projection.rateError, 0, accuracy: 1e-6)
  }

  func testSlowingRecoversAPercentagePerDay() throws {
    let points = (0..<28).map {
      DataPoint(date: date(Double($0)), value: 100 * exp(-0.002 * Double($0)))
    }
    let projection = try XCTUnwrap(Projection.fit(points, model: .slowing))
    guard case .exponential(let rate) = projection.shape else {
      return XCTFail("expected an exponential fit")
    }
    XCTAssertEqual(rate, -0.002, accuracy: 1e-9)
    XCTAssertEqual(projection.anchorKilograms, 100 * exp(-0.054), accuracy: 1e-6)
    let reached = try XCTUnwrap(projection.date(reaching: 90))
    let days = log(90 / projection.anchorKilograms) / -0.002
    XCTAssertEqual(reached.timeIntervalSince(date(27)) / 86_400, days, accuracy: 1e-6)
  }

  func testCurveFollowsAndCanTurnBack() throws {
    // Losing 0.3 kg/day at first, easing: y = 100 − 0.3x + 0.004x².
    let points = (0..<28).map { day -> DataPoint in
      let x = Double(day)
      return DataPoint(date: date(x), value: 100 - 0.3 * x + 0.004 * x * x)
    }
    let projection = try XCTUnwrap(Projection.fit(points, model: .curve))
    guard case .quadratic(let b, let c) = projection.shape else {
      return XCTFail("expected a quadratic fit")
    }
    XCTAssertEqual(c, 0.004, accuracy: 1e-9)
    XCTAssertEqual(b, -0.084, accuracy: 1e-9)
    XCTAssertEqual(projection.anchorKilograms, 94.816, accuracy: 1e-9)
    // It bottoms out near 94.4 kg, so it never reaches 94.
    XCTAssertNil(projection.date(reaching: 94))
    let reached = try XCTUnwrap(projection.date(reaching: 94.5))
    XCTAssertEqual(reached.timeIntervalSince(date(27)) / 86_400, 4.91, accuracy: 0.01)
  }

  func testCurveNeedsTwoWeeksAndFallsBackToALine() throws {
    let points = (0..<10).map { DataPoint(date: date(Double($0)), value: 100 - 0.1 * Double($0)) }
    let projection = try XCTUnwrap(Projection.fit(points, model: .curve))
    XCTAssertEqual(projection.shape, .line(kilogramsPerDay: projection.kilogramsPerDay))
  }

  func testNoisyWeighInsGiveADateRange() throws {
    let samples = (0..<28).map { day -> WeightSample in
      let noise = day.isMultiple(of: 2) ? 0.4 : -0.4
      return WeightSample(date: date(Double(day)), kilograms: 100 - 0.15 * Double(day) + noise)
    }
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 80, milestonePercents: [50])
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: .scale, now: date(28), calendar: calendar)
    let milestone = analysis.milestones[0]
    let projected = try XCTUnwrap(milestone.projectedOn)
    let range = try XCTUnwrap(milestone.projectedRange)
    XCTAssertLessThan(range.lowerBound, projected)
    XCTAssertGreaterThan(range.upperBound, projected)
  }

  func testSinceStartWindowFitsEverythingSinceTheGoalStarted() throws {
    // Losing 0.3 kg/day for 30 days, then 0.1 kg/day for 30 more.
    let samples = (0..<60).map { day -> WeightSample in
      let d = Double(day)
      let kilograms = day < 30 ? 100 - 0.3 * d : 91 - 0.1 * (d - 30)
      return WeightSample(date: date(d), kilograms: kilograms)
    }
    let goal = Goal(startDate: day0, startKilograms: 100, targetKilograms: 80)
    let recent = WeightAnalysis(
      samples: samples, goal: goal, projectionWindowDays: 28, now: date(60), calendar: calendar)
    XCTAssertEqual(try XCTUnwrap(recent.projection).kilogramsPerDay, -0.1, accuracy: 1e-9)

    let sinceStart = WeightAnalysis(
      samples: samples, goal: goal, projectionWindowDays: WeightAnalysis.sinceStartWindow,
      now: date(60), calendar: calendar)
    let pace = try XCTUnwrap(sinceStart.projection).kilogramsPerDay
    XCTAssertLessThan(pace, -0.15, "Includes the faster first month")
    XCTAssertGreaterThan(pace, -0.3)
  }

  func testDownsampleAveragesAndKeepsTheLastPoint() {
    let points = (0..<1000).map { DataPoint(date: date(Double($0)), value: Double($0)) }
    let thinned = Downsample.averaged(points, maxCount: 300)
    XCTAssertLessThanOrEqual(thinned.count, 300)
    XCTAssertEqual(thinned.last, points.last)
    // Each chunk of 4 consecutive values averages to its middle: 1.5, 5.5, ...
    XCTAssertEqual(thinned[0].value, 1.5, accuracy: 1e-9)
    XCTAssertEqual(thinned[1].value, 5.5, accuracy: 1e-9)
    XCTAssertEqual(zip(thinned, thinned.dropFirst()).allSatisfy { $0.date < $1.date }, true)
    // Short series come back untouched.
    let short = Array(points.prefix(10))
    XCTAssertEqual(Downsample.averaged(short, maxCount: 300), short)
  }

  func testAmountMilestonesEverySetStep() {
    // 100 kg to 88 kg, a milestone every 5 kg: 95, 90, then the goal.
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 88, milestoneMode: .amount,
      milestoneStepKilograms: 5)
    let milestones = Milestones.build(
      goal: goal, readings: [], projection: nil, calendar: calendar)
    assertWeights(milestones, [95, 90, 88])
    XCTAssertEqual(milestones[0].kind, .amount(5))
    XCTAssertEqual(milestones[1].title(mode: .amount, isLoss: true, unit: .kilograms), "10 kg lost")
    XCTAssertEqual(milestones.last?.kind, .goal)
  }

  func testAmountMilestonesDefaultToFivePoundsAndWorkForGains() {
    let pound = WeightUnit.kilogramsPerPound
    let goal = Goal(
      startDate: day0, startKilograms: 150 * pound, targetKilograms: 162 * pound,
      milestoneMode: .amount)
    let milestones = Milestones.build(
      goal: goal, readings: [], projection: nil, calendar: calendar)
    assertWeights(milestones, [155 * pound, 160 * pound, 162 * pound])
    XCTAssertEqual(milestones[0].title(mode: .amount, isLoss: false, unit: .pounds), "5 lb gained")
  }

  func testAmountMilestonesGetForecastDatesWithTheAppDefaults() throws {
    // 230 lb to 190 lb, a milestone every 5 lb; losing about 1.4 lb a week for 9 weeks.
    let pound = WeightUnit.kilogramsPerPound
    let samples = (0..<63).map { day -> WeightSample in
      let noise = day.isMultiple(of: 3) ? 0.6 : (day.isMultiple(of: 2) ? -0.4 : 0.1)
      return WeightSample(
        date: date(Double(day)), kilograms: (230 - 0.2 * Double(day) + noise) * pound)
    }
    let goal = Goal(
      startDate: day0, startKilograms: 230 * pound, targetKilograms: 190 * pound,
      milestoneMode: .amount, milestoneStepKilograms: 5 * pound)
    for basis in ProgressBasis.allCases {
      for model in ForecastModel.allCases where model != .curve {
        let analysis = WeightAnalysis(
          samples: samples, goal: goal, basis: basis, smoothing: .medium, model: model,
          projectionWindowDays: 56, now: date(63), calendar: calendar)
        XCTAssertEqual(analysis.milestones.count, 8)
        for milestone in analysis.milestones where !milestone.isReached {
          XCTAssertNotNil(
            milestone.projectedOn, "\(basis) \(model): \(milestone.id) has no date")
        }
      }
    }
  }

  func testBMICategories() {
    XCTAssertEqual(BMICategory(bmi: 17), .underweight)
    XCTAssertEqual(BMICategory(bmi: 18.5), .healthy)
    XCTAssertEqual(BMICategory(bmi: 24.9), .healthy)
    XCTAssertEqual(BMICategory(bmi: 25), .overweight)
    XCTAssertEqual(BMICategory(bmi: 34.9), .obesity1)
    XCTAssertEqual(BMICategory(bmi: 41), .obesity3)
    XCTAssertEqual(BMICategory.healthy.rangeDescription, "18.5 to 24.9")
    XCTAssertEqual(BMICategory.underweight.rangeDescription, "Below 18.5")
    XCTAssertEqual(BMICategory.obesity3.rangeDescription, "40 and over")
  }

  func testBMIScaleFromAWeighIn() throws {
    // 1.8 m tall: 97.2 kg is a BMI of 30.
    let scale = try XCTUnwrap(BMIScale(kilograms: 97.2, bmi: 30))
    XCTAssertEqual(scale.heightSquared, 3.24, accuracy: 1e-9)
    XCTAssertEqual(scale.kilograms(atBMI: 25), 81, accuracy: 1e-9)
    let healthy = scale.kilograms(for: .healthy)
    XCTAssertEqual(try XCTUnwrap(healthy.low), 59.94, accuracy: 1e-9)
    XCTAssertEqual(try XCTUnwrap(healthy.high), 81, accuracy: 1e-9)
    XCTAssertEqual(scale.changeToHealthy(from: 97.2), -16.2, accuracy: 1e-9)
    XCTAssertEqual(scale.changeToHealthy(from: 70), 0)
    XCTAssertEqual(scale.changeToHealthy(from: 55), 4.94, accuracy: 1e-9)
  }

  func testCurveThatLevelsOffBeforeTheGoalFallsBackToSlowing() throws {
    // Losing 0.3 kg/day at first and easing: the fitted curve bottoms out near 94.4 kg.
    let samples = (0..<28).map { day -> WeightSample in
      let x = Double(day)
      return WeightSample(date: date(x), kilograms: 100 - 0.3 * x + 0.004 * x * x)
    }
    let goal = Goal(
      startDate: day0, startKilograms: 100, targetKilograms: 90, milestoneMode: .amount,
      milestoneStepKilograms: 2)
    let analysis = WeightAnalysis(
      samples: samples, goal: goal, basis: .scale, model: .curve, projectionWindowDays: 28,
      now: date(28), calendar: calendar)
    XCTAssertTrue(analysis.curveFellBack)
    guard case .exponential = try XCTUnwrap(analysis.projection).shape else {
      return XCTFail("expected the slowing forecast")
    }
    for milestone in analysis.milestones where !milestone.isReached {
      XCTAssertNotNil(milestone.projectedOn, "\(milestone.id) has no date")
    }

    // A curve that does reach the goal keeps its shape.
    let reachable = Goal(startDate: day0, startKilograms: 100, targetKilograms: 94.6)
    let kept = WeightAnalysis(
      samples: samples, goal: reachable, basis: .scale, model: .curve, projectionWindowDays: 28,
      now: date(28), calendar: calendar)
    XCTAssertFalse(kept.curveFellBack)
    guard case .quadratic = try XCTUnwrap(kept.projection).shape else {
      return XCTFail("expected the curve")
    }
  }
}
