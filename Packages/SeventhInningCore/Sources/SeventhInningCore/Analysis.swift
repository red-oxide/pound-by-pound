// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

private let secondsPerDay = 86_400.0

public enum DailyValues {
  /// One reading per calendar day: the earliest that has the metric, which is usually the
  /// morning weigh-in. Smooths out the duplicates a smart scale tends to produce.
  public static func earliestPerDay(
    _ samples: [WeightSample], metric: BodyMetric = .weight, calendar: Calendar = .current
  ) -> [DataPoint] {
    var byDay: [Date: DataPoint] = [:]
    for sample in samples {
      guard let value = metric.value(of: sample) else { continue }
      let day = calendar.startOfDay(for: sample.date)
      if let existing = byDay[day], existing.date <= sample.date { continue }
      byDay[day] = DataPoint(date: sample.date, value: value)
    }
    return byDay.values.sorted { $0.date < $1.date }
  }
}

public enum Trend {
  /// The trend line for `smoothing`: an exponentially smoothed average, or the 7-day average.
  public static func smoothed(_ points: [DataPoint], smoothing: TrendSmoothing) -> [DataPoint] {
    if let dailySmoothing = smoothing.dailySmoothing {
      return smoothed(points, dailySmoothing: dailySmoothing)
    }
    return rollingAverage(points)
  }

  /// Exponentially smoothed moving average (the "Hacker's Diet" trend line), adjusted for
  /// gaps between weigh-ins: a reading after a 3-day gap moves the trend more than one a day later.
  public static func smoothed(_ points: [DataPoint], dailySmoothing: Double = 0.1) -> [DataPoint] {
    guard let first = points.first else { return [] }
    var value = first.value
    var lastDate = first.date
    var result = [DataPoint(date: first.date, value: value)]
    result.reserveCapacity(points.count)
    for point in points.dropFirst() {
      let days = max(point.date.timeIntervalSince(lastDate) / secondsPerDay, 0)
      let alpha = 1 - pow(1 - dailySmoothing, days)
      value += alpha * (point.value - value)
      lastDate = point.date
      result.append(DataPoint(date: point.date, value: value))
    }
    return result
  }

  /// The average of the readings in the `days` days ending at each one.
  public static func rollingAverage(_ points: [DataPoint], days: Double = 7) -> [DataPoint] {
    var result: [DataPoint] = []
    result.reserveCapacity(points.count)
    var start = 0
    var sum = 0.0
    for (index, point) in points.enumerated() {
      sum += point.value
      let cutoff = point.date.addingTimeInterval(-days * secondsPerDay)
      while points[start].date <= cutoff {
        sum -= points[start].value
        start += 1
      }
      result.append(DataPoint(date: point.date, value: sum / Double(index - start + 1)))
    }
    return result
  }
}

public enum Downsample {
  /// At most `maxCount` points, each the average of a run of neighbouring ones, for
  /// drawing years of weigh-ins on a phone-sized chart. The last point is kept as it
  /// is, so a trend line still ends at today's value.
  public static func averaged(_ points: [DataPoint], maxCount: Int) -> [DataPoint] {
    guard maxCount > 1, points.count > maxCount, let last = points.last else { return points }
    let size = Int((Double(points.count - 1) / Double(maxCount - 1)).rounded(.up))
    var result: [DataPoint] = []
    result.reserveCapacity(maxCount)
    var start = 0
    while start < points.count - 1 {
      let chunk = points[start..<min(start + size, points.count - 1)]
      let seconds = chunk.map { $0.date.timeIntervalSinceReferenceDate }.reduce(0, +)
      let value = chunk.map(\.value).reduce(0, +)
      let count = Double(chunk.count)
      result.append(
        DataPoint(date: Date(timeIntervalSinceReferenceDate: seconds / count), value: value / count)
      )
      start += size
    }
    result.append(last)
    return result
  }
}

/// A fit of recent weigh-ins, used to forecast when a weight will be reached.
public struct Projection: Equatable, Sendable {
  public enum Shape: Equatable, Sendable {
    /// weight = anchor + kilogramsPerDay · days
    case line(kilogramsPerDay: Double)
    /// weight = anchor · e^(rate · days): the same percentage every day.
    case exponential(rate: Double)
    /// weight = anchor + b · days + c · days²
    case quadratic(b: Double, c: Double)
  }

  /// Date of the latest reading in the fit.
  public let anchorDate: Date
  /// Fitted weight on `anchorDate`.
  public let anchorKilograms: Double
  public let shape: Shape
  /// Standard error of the shape's rate (the line's slope, the exponential rate or the
  /// quadratic's b): how sure the fit is about the pace.
  public let rateError: Double

  public init(anchorDate: Date, anchorKilograms: Double, shape: Shape, rateError: Double = 0) {
    self.anchorDate = anchorDate
    self.anchorKilograms = anchorKilograms
    self.shape = shape
    self.rateError = rateError
  }

  public init(anchorDate: Date, anchorKilograms: Double, kilogramsPerDay: Double) {
    self.init(
      anchorDate: anchorDate, anchorKilograms: anchorKilograms,
      shape: .line(kilogramsPerDay: kilogramsPerDay))
  }

  /// The pace at the latest reading.
  public var kilogramsPerDay: Double {
    switch shape {
    case .line(let slope): slope
    case .exponential(let rate): anchorKilograms * rate
    case .quadratic(let b, _): b
    }
  }

  public var kilogramsPerWeek: Double { kilogramsPerDay * 7 }

  public func weight(at date: Date) -> Double {
    let days = date.timeIntervalSince(anchorDate) / secondsPerDay
    switch shape {
    case .line(let slope): return anchorKilograms + slope * days
    case .exponential(let rate): return anchorKilograms * exp(rate * days)
    case .quadratic(let b, let c): return anchorKilograms + b * days + c * days * days
    }
  }

  /// When the fit reaches `kilograms`, or nil if it is flat, heading the other way or
  /// turns back first. Forecasts beyond `horizonDays` are treated as "not in sight".
  public func date(reaching kilograms: Double, horizonDays: Double = 3 * 365) -> Date? {
    let delta = kilograms - anchorKilograms
    if abs(delta) < 1e-9 { return anchorDate }
    let days: Double?
    switch shape {
    case .line(let slope):
      days = abs(slope) > 1e-6 ? delta / slope : nil
    case .exponential(let rate):
      days =
        abs(rate) > 1e-9 && kilograms > 0 && anchorKilograms > 0
        ? log(kilograms / anchorKilograms) / rate : nil
    case .quadratic(let b, let c):
      if abs(c) < 1e-12 {
        days = abs(b) > 1e-6 ? delta / b : nil
      } else {
        // The first time c·x² + b·x reaches delta.
        let discriminant = b * b + 4 * c * delta
        if discriminant < 0 {
          days = nil
        } else {
          let root = discriminant.squareRoot()
          days = [(-b + root) / (2 * c), (-b - root) / (2 * c)].filter { $0 > 0 }.min()
        }
      }
    }
    guard let days, days > 0, days <= horizonDays else { return nil }
    return anchorDate.addingTimeInterval(days * secondsPerDay)
  }

  /// The same fit with its pace moved by `sigmas` standard errors: a faster or slower
  /// version, for the likely range of a forecast date.
  public func adjusted(by sigmas: Double) -> Projection {
    let change = sigmas * rateError
    let moved: Shape
    switch shape {
    case .line(let slope): moved = .line(kilogramsPerDay: slope + change)
    case .exponential(let rate): moved = .exponential(rate: rate + change)
    case .quadratic(let b, let c): moved = .quadratic(b: b + change, c: c)
    }
    return Projection(
      anchorDate: anchorDate, anchorKilograms: anchorKilograms, shape: moved,
      rateError: rateError)
  }

  /// When the trend reaches `kilograms` if weigh-ins follow this fit from now on. The
  /// trend lags the weigh-ins, so this comes later than `date(reaching:)`, and it still
  /// gives a date when the fit has already passed `kilograms` but the trend hasn't.
  /// `daily` is the daily weigh-ins so far and `trend` their trend line.
  public func trendDate(
    reaching kilograms: Double, daily: [DataPoint], trend: [DataPoint],
    smoothing: TrendSmoothing, isLoss: Bool, horizonDays: Int = 3 * 365
  ) -> Date? {
    func reached(_ value: Double) -> Bool { isLoss ? value <= kilograms : value >= kilograms }

    if let dailySmoothing = smoothing.dailySmoothing {
      guard let start = trend.last else { return nil }
      var value = start.value
      var date = start.date
      for _ in 0..<horizonDays {
        date = date.addingTimeInterval(secondsPerDay)
        value += dailySmoothing * (weight(at: date) - value)
        if reached(value) { return date }
      }
      return nil
    }

    // 7-day average: the real weigh-ins of the last week, then the fit's, day by day.
    guard let last = daily.last else { return nil }
    var window = daily.filter { $0.date > last.date.addingTimeInterval(-7 * secondsPerDay) }
    var date = last.date
    for _ in 0..<horizonDays {
      date = date.addingTimeInterval(secondsPerDay)
      window.append(DataPoint(date: date, value: weight(at: date)))
      let cutoff = date.addingTimeInterval(-7 * secondsPerDay)
      window.removeAll { $0.date <= cutoff }
      let average = window.map(\.value).reduce(0, +) / Double(window.count)
      if reached(average) { return date }
    }
    return nil
  }

  /// When a weigh-in should reach `kilograms`: where the fit crosses it, or the day after
  /// the latest reading when the fit has already passed it while heading toward the goal
  /// (the next weigh-in should get there).
  public func readingDate(reaching kilograms: Double, isLoss: Bool) -> Date? {
    if let date = date(reaching: kilograms) { return date }
    let headingThere = isLoss ? kilogramsPerDay < 0 : kilogramsPerDay > 0
    let alreadyPast = isLoss ? anchorKilograms <= kilograms : anchorKilograms >= kilograms
    return headingThere && alreadyPast ? anchorDate.addingTimeInterval(secondsPerDay) : nil
  }

  /// Fits `model` to the last `windowDays` of daily readings. Needs at least 3 readings
  /// spanning 6+ days; the curve needs 5 over 14+ days and falls back to a line before that.
  public static func fit(
    _ points: [DataPoint], windowDays: Int = 28, model: ForecastModel = .line
  ) -> Projection? {
    guard let lastDate = points.last?.date else { return nil }
    let windowStart = lastDate.addingTimeInterval(-Double(windowDays) * secondsPerDay)
    let recent = points.filter { $0.date >= windowStart }
    guard recent.count >= 3,
      let firstDate = recent.first?.date,
      lastDate.timeIntervalSince(firstDate) >= 6 * secondsPerDay
    else { return nil }

    // x = 0 is the latest reading, so the constant term is the fitted weight that day.
    let xs = recent.map { $0.date.timeIntervalSince(lastDate) / secondsPerDay }
    let ys = recent.map(\.value)
    let even = Array(repeating: 1.0, count: xs.count)

    switch model {
    case .line:
      return line(xs, ys, weights: even, anchorDate: lastDate)
    case .weightedLine:
      // A weigh-in counts half as much for every quarter of the window it is old.
      let halfLife = max(Double(windowDays) / 4, 3)
      let weights = xs.map { pow(0.5, -$0 / halfLife) }
      return line(xs, ys, weights: weights, anchorDate: lastDate)
    case .slowing:
      guard ys.allSatisfy({ $0 > 0 }),
        let fit = LeastSquares.fit(xs, ys.map { log($0) }, weights: even, degree: 1)
      else { return nil }
      return Projection(
        anchorDate: lastDate, anchorKilograms: exp(fit.coefficients[0]),
        shape: .exponential(rate: fit.coefficients[1]), rateError: fit.errors[1])
    case .curve:
      guard recent.count >= 5, lastDate.timeIntervalSince(firstDate) >= 14 * secondsPerDay,
        let fit = LeastSquares.fit(xs, ys, weights: even, degree: 2)
      else { return line(xs, ys, weights: even, anchorDate: lastDate) }
      return Projection(
        anchorDate: lastDate, anchorKilograms: fit.coefficients[0],
        shape: .quadratic(b: fit.coefficients[1], c: fit.coefficients[2]),
        rateError: fit.errors[1])
    }
  }

  private static func line(_ xs: [Double], _ ys: [Double], weights: [Double], anchorDate: Date)
    -> Projection?
  {
    guard let fit = LeastSquares.fit(xs, ys, weights: weights, degree: 1) else { return nil }
    return Projection(
      anchorDate: anchorDate, anchorKilograms: fit.coefficients[0],
      shape: .line(kilogramsPerDay: fit.coefficients[1]), rateError: fit.errors[1])
  }
}

/// Weighted polynomial least squares, small enough to solve directly.
enum LeastSquares {
  /// Coefficients c₀…c_degree of y ≈ Σ cᵢ·xⁱ, with each one's standard error.
  static func fit(_ xs: [Double], _ ys: [Double], weights: [Double], degree: Int)
    -> (coefficients: [Double], errors: [Double])?
  {
    let size = degree + 1
    guard xs.count > size else { return nil }
    var matrix = Array(repeating: Array(repeating: 0.0, count: size), count: size)
    var vector = Array(repeating: 0.0, count: size)
    for (x, (y, w)) in zip(xs, zip(ys, weights)) {
      var powers = [1.0]
      for _ in 0..<(2 * degree) { powers.append(powers.last! * x) }
      for i in 0..<size {
        vector[i] += w * powers[i] * y
        for j in 0..<size { matrix[i][j] += w * powers[i + j] }
      }
    }
    guard let coefficients = solve(matrix, vector) else { return nil }

    var weightedSquares = 0.0
    for (x, (y, w)) in zip(xs, zip(ys, weights)) {
      var fitted = 0.0
      var power = 1.0
      for c in coefficients {
        fitted += c * power
        power *= x
      }
      weightedSquares += w * (y - fitted) * (y - fitted)
    }
    let variance = weightedSquares / Double(xs.count - size)
    var errors: [Double] = []
    for k in 0..<size {
      var unit = Array(repeating: 0.0, count: size)
      unit[k] = 1
      guard let column = solve(matrix, unit) else { return nil }
      errors.append((max(variance * column[k], 0)).squareRoot())
    }
    return (coefficients, errors)
  }

  /// Gaussian elimination with partial pivoting.
  private static func solve(_ matrix: [[Double]], _ vector: [Double]) -> [Double]? {
    var a = matrix
    var b = vector
    let n = b.count
    for column in 0..<n {
      let pivot = (column..<n).max { abs(a[$0][column]) < abs(a[$1][column]) }!
      guard abs(a[pivot][column]) > 1e-12 else { return nil }
      a.swapAt(column, pivot)
      b.swapAt(column, pivot)
      for row in (column + 1)..<n {
        let factor = a[row][column] / a[column][column]
        for k in column..<n { a[row][k] -= factor * a[column][k] }
        b[row] -= factor * b[column]
      }
    }
    var x = Array(repeating: 0.0, count: n)
    for row in stride(from: n - 1, through: 0, by: -1) {
      var sum = b[row]
      for k in (row + 1)..<n { sum -= a[row][k] * x[k] }
      x[row] = sum / a[row][row]
    }
    return x
  }
}

public struct Milestone: Identifiable, Hashable, Sendable {
  public enum Kind: Hashable, Sendable {
    case percent(Double)
    /// This many kilograms lost or gained since the start.
    case amount(Double)
    case goal
  }

  public let kind: Kind
  public let targetKilograms: Double
  /// First day the trend weight reached the target (since the goal's start date).
  public let reachedOn: Date?
  /// Forecast date, only for milestones not yet reached.
  public let projectedOn: Date?
  /// Likely range around `projectedOn`, from how sure the fit is about the pace.
  public var projectedRange: ClosedRange<Date>? = nil

  public var id: String {
    switch kind {
    case .percent(let p): "p\(Int((p * 10).rounded()))"
    case .amount(let kilograms): "a\(Int((kilograms * 1000).rounded()))"
    case .goal: "goal"
    }
  }

  public var isReached: Bool { reachedOn != nil }

  public func title(mode: MilestoneMode, isLoss: Bool, unit: WeightUnit) -> String {
    switch kind {
    case .goal:
      return "Goal"
    case .amount(let kilograms):
      let amount = unit.fromKilograms(kilograms).formatted(
        .number.precision(.fractionLength(0...1)))
      return "\(amount) \(unit.symbol) \(isLoss ? "lost" : "gained")"
    case .percent(let p):
      let pct = p.formatted(.number.precision(.fractionLength(0...1)))
      switch mode {
      case .progressToGoal, .amount: return "\(pct)% of the way"
      case .bodyWeight: return "\(pct)% body weight \(isLoss ? "lost" : "gained")"
      }
    }
  }
}

public enum Milestones {
  public static func build(
    goal: Goal, readings: [DataPoint], projection: Projection?,
    forecast: ((Double) -> Date?)? = nil, forecastRange: ((Double) -> ClosedRange<Date>?)? = nil,
    calendar: Calendar = .current
  ) -> [Milestone] {
    // How a milestone's date is forecast: by default where the line crosses it.
    let forecast = forecast ?? { projection?.date(reaching: $0) }
    var targets: [(Milestone.Kind, Double)] = []
    let direction: Double = goal.isLoss ? -1 : 1

    if goal.milestoneMode == .amount {
      // Every step from the start until the goal, which is always the last milestone.
      let step = abs(goal.milestoneStepKilograms ?? Goal.defaultStepKilograms)
      if step > 0 {
        for count in 1...200 {
          let change = step * Double(count)
          let kilograms = goal.startKilograms + direction * change
          if goal.hasReached(goal.targetKilograms, at: kilograms) { break }
          targets.append((.amount(change), kilograms))
        }
      }
    }

    for p in Set(goal.milestonePercents).sorted() where p > 0 && goal.milestoneMode != .amount {
      let kilograms: Double
      switch goal.milestoneMode {
      case .progressToGoal, .amount:
        guard p < 100 else { continue }
        kilograms = goal.startKilograms + goal.totalChange * p / 100
      case .bodyWeight:
        kilograms = goal.startKilograms * (1 + direction * p / 100)
        // A body-weight milestone at or past the goal is covered by the goal itself.
        if goal.hasReached(goal.targetKilograms, at: kilograms) { continue }
      }
      targets.append((.percent(p), kilograms))
    }
    targets.append((.goal, goal.targetKilograms))

    let start = calendar.startOfDay(for: goal.startDate)
    // A milestone is reached the first time one of these readings (trend values or
    // scale readings, by the chosen basis) gets to it.
    let sinceStart = readings.filter { $0.date >= start }

    return targets.map { kind, kilograms in
      let reached = sinceStart.first { goal.hasReached(kilograms, at: $0.value) }?.date
      let projected = reached == nil ? forecast(kilograms) : nil
      return Milestone(
        kind: kind, targetKilograms: kilograms, reachedOn: reached, projectedOn: projected,
        projectedRange: projected == nil ? nil : forecastRange?(kilograms))
    }
  }
}

/// How the current pace compares with the goal's target date.
public struct Schedule: Equatable, Sendable {
  public let targetDate: Date
  /// Pace needed from the current weight to hit the goal on time (signed, per week).
  public let requiredKilogramsPerWeek: Double
  public let projectedGoalDate: Date?

  /// Positive = ahead of schedule, negative = behind. Nil without a projection.
  public var daysAhead: Double? {
    projectedGoalDate.map { targetDate.timeIntervalSince($0) / secondsPerDay }
  }
}

/// Everything the UI shows, computed from the raw samples and the goal.
public struct WeightAnalysis: Sendable {
  /// A `projectionWindowDays` that fits the forecast to everything since the goal's start.
  public static let sinceStartWindow = 0

  public let daily: [DataPoint]
  public let trend: [DataPoint]
  /// Every weigh-in, oldest first, not just one per day.
  public let readings: [DataPoint]
  public let basis: ProgressBasis
  public let smoothing: TrendSmoothing
  public let model: ForecastModel
  public let projection: Projection?
  /// Days of readings the forecast looks back over, so other metrics can be forecast
  /// the same way.
  public let windowDays: Int
  /// The curve levelled off before the goal, so `projection` is the slowing forecast
  /// instead, and every milestone still gets a date.
  public let curveFellBack: Bool
  public let milestones: [Milestone]
  public let schedule: Schedule?

  public init(
    samples: [WeightSample], goal: Goal?, basis: ProgressBasis = .trend,
    smoothing: TrendSmoothing = .medium, model: ForecastModel = .line,
    projectionWindowDays: Int = 28, now: Date = .now, calendar: Calendar = .current
  ) {
    self.basis = basis
    self.smoothing = smoothing
    self.model = model
    daily = DailyValues.earliestPerDay(samples, calendar: calendar)
    trend = Trend.smoothed(daily, smoothing: smoothing)
    readings = samples.sorted { $0.date < $1.date }.map {
      DataPoint(date: $0.date, value: $0.kilograms)
    }
    // 0 (`sinceStartWindow`) looks back to the goal's start date.
    let windowDays: Int
    if projectionWindowDays > 0 {
      windowDays = projectionWindowDays
    } else if let goal, let last = daily.last {
      let sinceStart = last.date.timeIntervalSince(calendar.startOfDay(for: goal.startDate))
      windowDays = max(Int((sinceStart / secondsPerDay).rounded(.up)), 7)
    } else {
      windowDays = 36_500
    }
    self.windowDays = windowDays
    var fitted = Projection.fit(daily, windowDays: windowDays, model: model)
    var fellBack = false
    // A curve whose pace has been easing can bottom out before the goal and give the
    // last milestones no date. Use the slowing forecast for the dates then, which also
    // has the pace easing but never turns back.
    if model == .curve, let goal, let curve = fitted, case .quadratic = curve.shape,
      curve.date(reaching: goal.targetKilograms) == nil,
      let slowing = Projection.fit(daily, windowDays: windowDays, model: .slowing),
      slowing.date(reaching: goal.targetKilograms) != nil
    {
      fitted = slowing
      fellBack = true
    }
    projection = fitted
    curveFellBack = fellBack

    guard let goal else {
      milestones = []
      schedule = nil
      return
    }
    // Forecast each milestone the way it will be counted as reached: by when the
    // trend should cross it, or by when a weigh-in should get to it.
    let (daily, trend) = (self.daily, self.trend)
    let dateBy: (Projection, Double) -> Date? = { projection, kilograms in
      switch basis {
      case .scale:
        return projection.readingDate(reaching: kilograms, isLoss: goal.isLoss)
      case .trend:
        return projection.trendDate(
          reaching: kilograms, daily: daily, trend: trend, smoothing: smoothing,
          isLoss: goal.isLoss)
      }
    }
    let forecast: (Double) -> Date? = { [projection] kilograms in
      projection.flatMap { dateBy($0, kilograms) }
    }
    // One standard error faster and slower: roughly two chances in three of landing between.
    let forecastRange: (Double) -> ClosedRange<Date>? = { [projection] kilograms in
      guard let projection, projection.rateError > 0,
        let faster = dateBy(projection.adjusted(by: goal.isLoss ? -1 : 1), kilograms),
        let slower = dateBy(projection.adjusted(by: goal.isLoss ? 1 : -1), kilograms),
        faster != slower
      else { return nil }
      return min(faster, slower)...max(faster, slower)
    }
    milestones = Milestones.build(
      goal: goal, readings: basis == .scale ? readings : trend, projection: projection,
      forecast: forecast, forecastRange: forecastRange, calendar: calendar)

    let current = basis == .scale ? readings.last?.value : trend.last?.value
    if let targetDate = goal.targetDate, targetDate > now, let current {
      let weeksLeft = targetDate.timeIntervalSince(now) / secondsPerDay / 7
      let goalDate = milestones.last?.reachedOn ?? milestones.last?.projectedOn
      schedule = Schedule(
        targetDate: targetDate,
        requiredKilogramsPerWeek: (goal.targetKilograms - current) / weeksLeft,
        projectedGoalDate: goalDate
      )
    } else {
      schedule = nil
    }
  }

  /// Where you are by the chosen basis: what progress and "to go" use.
  public var currentKilograms: Double? { basis == .scale ? scaleKilograms : trendKilograms }
  /// Trend weight: the best estimate of where you actually are today.
  public var trendKilograms: Double? { trend.last?.value }
  /// The latest weigh-in.
  public var scaleKilograms: Double? { readings.last?.value }
  public var latestReading: DataPoint? { daily.last }
  public var nextMilestone: Milestone? { milestones.first { !$0.isReached } }

  /// True when the recent trend moves away from the goal.
  public func isTrendingAway(from goal: Goal) -> Bool {
    guard let projection else { return false }
    return goal.isLoss ? projection.kilogramsPerDay > 0 : projection.kilogramsPerDay < 0
  }
}

/// How a weight change splits between fat and lean mass, from the scale's
/// lean-body-mass readings (bioimpedance estimates, so treat as a rough guide).
public struct CompositionChange: Equatable, Sendable {
  public let from: Date
  public let to: Date
  public let weightKilograms: Double
  public let leanKilograms: Double
  /// Everything that isn't lean mass.
  public var fatKilograms: Double { weightKilograms - leanKilograms }

  /// Compares the first reading on or after `start` that has lean mass with the latest one.
  public static func since(_ start: Date, in samples: [WeightSample], calendar: Calendar = .current)
    -> CompositionChange?
  {
    let from = calendar.startOfDay(for: start)
    let withLean =
      samples
      .filter { $0.date >= from && $0.leanKilograms != nil }
      .sorted { $0.date < $1.date }
    guard let first = withLean.first, let last = withLean.last, last.date > first.date,
      let firstLean = first.leanKilograms, let lastLean = last.leanKilograms
    else { return nil }
    return CompositionChange(
      from: first.date,
      to: last.date,
      weightKilograms: last.kilograms - first.kilograms,
      leanKilograms: lastLean - firstLean
    )
  }
}
