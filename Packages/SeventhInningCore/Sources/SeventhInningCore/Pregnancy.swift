// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// A pregnancy, tracked against recommended weight gain instead of a weight-loss goal.
public struct Pregnancy: Codable, Identifiable, Equatable, Sendable {
  public var id = UUID()
  /// The estimated due date, 40 weeks after the first day of the last period.
  public var dueDate: Date
  /// When the pregnancy ended, once it has.
  public var endDate: Date?
  /// Weight before the pregnancy, for the gain and the guideline category.
  public var prePregnancyKilograms: Double
  /// Height squared in m², for pre-pregnancy BMI.
  public var heightSquared: Double?
  public var twins: Bool

  public init(
    dueDate: Date, endDate: Date? = nil, prePregnancyKilograms: Double,
    heightSquared: Double?, twins: Bool = false
  ) {
    self.dueDate = dueDate
    self.endDate = endDate
    self.prePregnancyKilograms = prePregnancyKilograms
    self.heightSquared = heightSquared
    self.twins = twins
  }

  static let secondsPerWeek = 7 * 86_400.0
  public static let fullTermWeeks = 40.0

  /// The first day of the last period, where pregnancy weeks are counted from.
  public var startDate: Date {
    dueDate.addingTimeInterval(-Self.fullTermWeeks * Self.secondsPerWeek)
  }

  /// The date it ended, or the due date while it's still going.
  public var expectedEnd: Date { endDate ?? dueDate }

  public var isActive: Bool { endDate == nil }

  /// Whether `date` falls within the pregnancy.
  public func contains(_ date: Date) -> Bool {
    date >= startDate && date <= (endDate ?? .distantFuture)
  }

  /// Weeks pregnant on `date`, counted from the last period (week 0 at the start).
  public func weeks(at date: Date) -> Double {
    date.timeIntervalSince(startDate) / Self.secondsPerWeek
  }

  /// "Week 24": the week you're in, as it's usually said (weeks + 1 days → that week).
  public func weekNumber(at date: Date) -> Int { max(Int(weeks(at: date)), 0) }

  public func trimester(at date: Date) -> Int {
    switch weeks(at: date) {
    case ..<14: 1
    case ..<28: 2
    default: 3
    }
  }

  public var prePregnancyBMI: Double? {
    heightSquared.map { prePregnancyKilograms / $0 }
  }

  /// The guideline group, from pre-pregnancy BMI.
  public var category: BMICategory? {
    prePregnancyBMI.map(BMICategory.init(bmi:))
  }

  /// The recommended total gain by full term, in kilograms.
  public var recommendedTotal: ClosedRange<Double>? {
    category.flatMap { GestationalWeightGain.total(for: $0, twins: twins) }
  }

  /// The recommended gain so far at `date`, in kilograms.
  public func recommendedGain(at date: Date) -> ClosedRange<Double>? {
    category.flatMap {
      GestationalWeightGain.range(atWeeks: weeks(at: date), category: $0, twins: twins)
    }
  }

  public func gain(at kilograms: Double) -> Double { kilograms - prePregnancyKilograms }

  public enum Status: Equatable, Sendable {
    case below, within, above
  }

  /// How a weight on `date` compares with the recommended gain by then.
  public func status(kilograms: Double, at date: Date) -> Status? {
    guard let range = recommendedGain(at: date) else { return nil }
    let gain = gain(at: kilograms)
    if gain < range.lowerBound { return .below }
    if gain > range.upperBound { return .above }
    return .within
  }
}

/// Recommended weight gain in pregnancy, from the US Institute of Medicine's 2009
/// guidelines (Weight Gain During Pregnancy: Reexamining the Guidelines), which ACOG
/// endorses. Totals depend on pre-pregnancy BMI; 0.5 to 2 kg is assumed in the first
/// trimester, with the rest spread evenly over weeks 13 to 40.
public enum GestationalWeightGain {
  public static let source =
    "US Institute of Medicine (2009) guidelines, endorsed by ACOG"

  static let firstTrimesterWeeks = 13.0
  static let firstTrimester = 0.5...2.0

  /// Recommended total gain by full term, in kilograms. Twins have only provisional
  /// ranges, and none for an underweight BMI.
  public static func total(for category: BMICategory, twins: Bool) -> ClosedRange<Double>? {
    if twins {
      switch category {
      case .underweight: return nil
      case .healthy: return 16.8...24.5
      case .overweight: return 14.1...22.7
      case .obesity1, .obesity2, .obesity3: return 11.5...19.1
      }
    }
    switch category {
    case .underweight: return 12.5...18
    case .healthy: return 11.5...16
    case .overweight: return 7...11.5
    case .obesity1, .obesity2, .obesity3: return 5...9
    }
  }

  /// The recommended gain so far after `weeks`, in kilograms: rising through the first
  /// trimester to 0.5–2 kg, then evenly to the full-term total at 40 weeks, then level.
  public static func range(atWeeks weeks: Double, category: BMICategory, twins: Bool)
    -> ClosedRange<Double>?
  {
    guard let total = total(for: category, twins: twins) else { return nil }
    let weeks = min(max(weeks, 0), Pregnancy.fullTermWeeks)
    if weeks <= firstTrimesterWeeks {
      let share = weeks / firstTrimesterWeeks
      return (firstTrimester.lowerBound * share)...(firstTrimester.upperBound * share)
    }
    let share = (weeks - firstTrimesterWeeks) / (Pregnancy.fullTermWeeks - firstTrimesterWeeks)
    let low = firstTrimester.lowerBound + (total.lowerBound - firstTrimester.lowerBound) * share
    let high = firstTrimester.upperBound + (total.upperBound - firstTrimester.upperBound) * share
    return low...high
  }
}

extension Array where Element == Pregnancy {
  /// The pregnancy a date falls in, if any.
  public func containing(_ date: Date) -> Pregnancy? { first { $0.contains(date) } }

  /// The one still going, if any.
  public var active: Pregnancy? { first(where: \.isActive) }
}
