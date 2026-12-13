// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// The adult BMI categories used by the WHO and CDC.
public enum BMICategory: String, CaseIterable, Identifiable, Sendable {
  case underweight
  case healthy
  case overweight
  case obesity1
  case obesity2
  case obesity3

  public var id: String { rawValue }

  /// The lowest BMI in the category.
  public var lowerBound: Double {
    switch self {
    case .underweight: 0
    case .healthy: 18.5
    case .overweight: 25
    case .obesity1: 30
    case .obesity2: 35
    case .obesity3: 40
    }
  }

  /// The BMI where the next category starts, or nil for the last one.
  public var upperBound: Double? {
    let all = Self.allCases
    let index = all.firstIndex(of: self)!
    return index + 1 < all.count ? all[index + 1].lowerBound : nil
  }

  public var title: String {
    switch self {
    case .underweight: "Underweight"
    case .healthy: "Healthy weight"
    case .overweight: "Overweight"
    case .obesity1: "Obesity, class 1"
    case .obesity2: "Obesity, class 2"
    case .obesity3: "Obesity, class 3"
    }
  }

  /// "Below 18.5", "18.5 to 24.9", "40 and over".
  public var rangeDescription: String {
    let low = lowerBound.formatted(.number.precision(.fractionLength(0...1)))
    guard let upper = upperBound else { return "\(low) and over" }
    let high = (upper - 0.1).formatted(.number.precision(.fractionLength(0...1)))
    return lowerBound == 0 ? "Below \(upper.formatted())" : "\(low) to \(high)"
  }

  public init(bmi: Double) {
    self = Self.allCases.last { bmi >= $0.lowerBound } ?? .underweight
  }
}

/// BMI is weight ÷ height². A scale that reports both gives the height, so the app
/// can turn BMI category limits into weights without asking for it.
public struct BMIScale: Equatable, Sendable {
  /// Height squared, in m².
  public let heightSquared: Double

  public init?(kilograms: Double, bmi: Double) {
    guard kilograms > 0, bmi > 0 else { return nil }
    heightSquared = kilograms / bmi
  }

  /// From the latest weigh-in that has a BMI.
  public init?(samples: [WeightSample]) {
    guard let sample = samples.last(where: { $0.bmi != nil }), let bmi = sample.bmi else {
      return nil
    }
    self.init(kilograms: sample.kilograms, bmi: bmi)
  }

  public func bmi(at kilograms: Double) -> Double { kilograms / heightSquared }

  public func kilograms(atBMI bmi: Double) -> Double { bmi * heightSquared }

  /// The weights a category covers at this height; the last one has no upper end.
  public func kilograms(for category: BMICategory) -> (low: Double?, high: Double?) {
    (
      category.lowerBound > 0 ? kilograms(atBMI: category.lowerBound) : nil,
      category.upperBound.map { kilograms(atBMI: $0) }
    )
  }

  /// How far from `kilograms` the healthy-weight category starts: negative to lose,
  /// positive to gain, zero when already in it.
  public func changeToHealthy(from kilograms: Double) -> Double {
    let range = self.kilograms(for: .healthy)
    if let high = range.high, kilograms >= high { return high - kilograms }
    if let low = range.low, kilograms < low { return low - kilograms }
    return 0
  }
}
