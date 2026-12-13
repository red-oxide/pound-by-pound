// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// Display unit. Everything is stored and computed in kilograms.
public enum WeightUnit: String, Codable, CaseIterable, Identifiable, Sendable {
  case pounds
  case kilograms

  public static let kilogramsPerPound = 0.45359237

  public var id: String { rawValue }

  public var symbol: String {
    switch self {
    case .pounds: "lb"
    case .kilograms: "kg"
    }
  }

  public func fromKilograms(_ kilograms: Double) -> Double {
    switch self {
    case .pounds: kilograms / Self.kilogramsPerPound
    case .kilograms: kilograms
    }
  }

  public func toKilograms(_ value: Double) -> Double {
    switch self {
    case .pounds: value * Self.kilogramsPerPound
    case .kilograms: value
    }
  }

  public static var localeDefault: WeightUnit {
    Locale.current.measurementSystem == .us ? .pounds : .kilograms
  }
}

/// One weigh-in as read from Apple Health (a smart scale through its app, or a manual entry).
public struct WeightSample: Identifiable, Hashable, Sendable {
  public let id: UUID
  public let date: Date
  public let kilograms: Double
  /// 0...100, matched from a body-fat sample taken at the same time, if any.
  public var bodyFatPercent: Double?
  /// Lean body mass in kilograms, matched the same way.
  public var leanKilograms: Double?
  /// Body mass index, matched the same way.
  public var bmi: Double?
  public let sourceName: String
  /// True when this app wrote the sample, so it may delete it.
  public let isFromThisApp: Bool

  public init(
    id: UUID = UUID(),
    date: Date,
    kilograms: Double,
    bodyFatPercent: Double? = nil,
    leanKilograms: Double? = nil,
    bmi: Double? = nil,
    sourceName: String = "",
    isFromThisApp: Bool = false
  ) {
    self.id = id
    self.date = date
    self.kilograms = kilograms
    self.bodyFatPercent = bodyFatPercent
    self.leanKilograms = leanKilograms
    self.bmi = bmi
    self.sourceName = sourceName
    self.isFromThisApp = isFromThisApp
  }
}

/// A dated value of one metric: a daily reading, a trend value or a projected value.
/// For weight and lean mass the value is in kilograms.
public struct DataPoint: Hashable, Sendable {
  public let date: Date
  public let value: Double

  public init(date: Date, value: Double) {
    self.date = date
    self.value = value
  }
}

/// The body measurements the app reads from Apple Health (smart scale apps usually write all four).
public enum BodyMetric: String, CaseIterable, Identifiable, Sendable {
  case weight
  case bodyFat
  case leanMass
  case bmi

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .weight: "Weight"
    case .bodyFat: "Body fat"
    case .leanMass: "Lean mass"
    case .bmi: "BMI"
    }
  }

  /// True when values are kilograms and should be shown in the user's unit.
  public var isMass: Bool { self == .weight || self == .leanMass }

  public func value(of sample: WeightSample) -> Double? {
    switch self {
    case .weight: sample.kilograms
    case .bodyFat: sample.bodyFatPercent
    case .leanMass: sample.leanKilograms
    case .bmi: sample.bmi
    }
  }
}

public enum MilestoneMode: String, Codable, CaseIterable, Identifiable, Sendable {
  /// Percent of the way from the starting weight to the goal (25% of the way there…).
  case progressToGoal
  /// Percent of starting body weight lost or gained (5% of body weight…).
  case bodyWeight
  /// Every set amount lost or gained (every 5 lb…), by `Goal.milestoneStepKilograms`.
  case amount

  public var id: String { rawValue }

  public var defaultPercents: [Double] {
    switch self {
    case .progressToGoal: [10, 25, 50, 75, 90]
    case .bodyWeight: [5, 10, 15, 20]
    case .amount: []
    }
  }
}

public struct Goal: Codable, Equatable, Sendable {
  public var startDate: Date
  public var startKilograms: Double
  public var targetKilograms: Double
  /// Optional date the user wants to reach the goal by.
  public var targetDate: Date?
  public var milestoneMode: MilestoneMode
  public var milestonePercents: [Double]
  /// The step for `.amount` milestones, in kilograms: a milestone every this much.
  public var milestoneStepKilograms: Double?
  /// A bulk, gaining to build muscle at a recommended pace; nil for an ordinary goal.
  /// Optional so goals saved before it existed still load.
  public var bulk: BulkExperience?

  public init(
    startDate: Date,
    startKilograms: Double,
    targetKilograms: Double,
    targetDate: Date? = nil,
    milestoneMode: MilestoneMode = .progressToGoal,
    milestonePercents: [Double]? = nil,
    milestoneStepKilograms: Double? = nil,
    bulk: BulkExperience? = nil
  ) {
    self.startDate = startDate
    self.startKilograms = startKilograms
    self.targetKilograms = targetKilograms
    self.targetDate = targetDate
    self.milestoneMode = milestoneMode
    self.milestonePercents = milestonePercents ?? milestoneMode.defaultPercents
    self.milestoneStepKilograms = milestoneStepKilograms
    self.bulk = bulk
  }

  /// 5 lb, the step for `.amount` milestones when none is set.
  public static let defaultStepKilograms = 5 * WeightUnit.kilogramsPerPound

  public var isLoss: Bool { targetKilograms < startKilograms }

  /// Signed change needed from start to goal (negative for a loss).
  public var totalChange: Double { targetKilograms - startKilograms }

  /// Fraction of the way from start to goal; may fall outside 0...1.
  public func progress(at kilograms: Double) -> Double {
    guard totalChange != 0 else { return 1 }
    return (kilograms - startKilograms) / totalChange
  }

  /// True when `kilograms` is at or past `threshold` in the goal's direction.
  public func hasReached(_ threshold: Double, at kilograms: Double) -> Bool {
    isLoss ? kilograms <= threshold : kilograms >= threshold
  }
}

/// What progress and milestones go by.
public enum ProgressBasis: String, Codable, CaseIterable, Identifiable, Sendable {
  /// The smoothed trend weight: steadier, so a light morning doesn't mark a milestone early.
  case trend
  /// The scale reading itself: the latest weigh-in, and a milestone counts the first
  /// time any weigh-in reaches it.
  case scale

  public var id: String { rawValue }
}

/// The shape of the forecast fitted to recent weigh-ins.
public enum ForecastModel: String, Codable, CaseIterable, Identifiable, Sendable {
  /// A straight line: the same change every week.
  case line
  /// A straight line that counts the latest weigh-ins more than older ones.
  case weightedLine
  /// The same percentage of your weight every week, so the pace eases as you get closer.
  case slowing
  /// A curve that bends with how your pace has been changing.
  case curve

  public var id: String { rawValue }
}

/// How the trend weight smooths daily weigh-ins.
public enum TrendSmoothing: String, Codable, CaseIterable, Identifiable, Sendable {
  case light
  case medium
  case heavy
  /// The plain average of the last 7 days of weigh-ins.
  case sevenDay

  public var id: String { rawValue }

  /// The share of the gap to each day's reading that the trend closes, or nil for the
  /// 7-day average.
  public var dailySmoothing: Double? {
    switch self {
    case .light: 0.2
    case .medium: 0.1
    case .heavy: 0.05
    case .sevenDay: nil
    }
  }
}
