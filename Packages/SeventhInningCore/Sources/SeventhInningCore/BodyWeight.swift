// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

extension Goal {
  /// The change from the starting weight as a percent of it: −5.8 means 5.8% of
  /// body weight lost. Shown everywhere, whatever the milestones count by.
  public func bodyWeightChangePercent(at kilograms: Double) -> Double {
    guard startKilograms > 0 else { return 0 }
    return (kilograms - startKilograms) / startKilograms * 100
  }

  /// "−5.8% body weight".
  public func bodyWeightChangeText(at kilograms: Double) -> String {
    "\(BodyWeightPercent.format(bodyWeightChangePercent(at: kilograms))) body weight"
  }
}

public enum BodyWeightPercent {
  /// "−5.8%", "+1.2%", "0%".
  public static func format(_ percent: Double) -> String {
    let rounded = (percent * 10).rounded() / 10
    guard rounded != 0 else { return "0%" }
    let number = abs(rounded).formatted(.number.precision(.fractionLength(1)))
    return "\(rounded < 0 ? "−" : "+")\(number)%"
  }
}

extension ProgressSnapshot {
  /// The change since the start as a percent of the starting weight, for the widgets.
  public var bodyWeightChangePercent: Double {
    guard startKilograms > 0 else { return 0 }
    return (currentKilograms - startKilograms) / startKilograms * 100
  }
}

/// Moving from one BMI category into the next on the way to the goal.
public struct BMICrossing: Equatable, Sendable, Identifiable {
  public let from: BMICategory
  public let to: BMICategory
  /// The weight where the new category starts.
  public let kilograms: Double
  /// When it's forecast to happen, if the forecast gets there.
  public let projectedOn: Date?

  public var id: String { "\(from.rawValue)-\(to.rawValue)" }
}

extension WeightAnalysis {
  /// When `kilograms` is forecast to be reached, counted the same way milestones are:
  /// by the trend crossing it, or by a weigh-in getting to it.
  public func forecastDate(reaching kilograms: Double, isLoss: Bool) -> Date? {
    guard let projection else { return nil }
    switch basis {
    case .scale:
      return projection.readingDate(reaching: kilograms, isLoss: isLoss)
    case .trend:
      return projection.trendDate(
        reaching: kilograms, daily: daily, trend: trend, smoothing: smoothing, isLoss: isLoss)
    }
  }

  /// The BMI categories still to move through between where you are and the goal,
  /// in order, each with its forecast date.
  public func bmiCrossings(goal: Goal, scale: BMIScale) -> [BMICrossing] {
    guard let current = currentKilograms else { return [] }
    let all = BMICategory.allCases
    var crossings: [BMICrossing] = []
    for (index, category) in all.enumerated() where index > 0 {
      let below = all[index - 1]
      let boundary = scale.kilograms(atBMI: category.lowerBound)
      if goal.isLoss, boundary <= current, boundary > goal.targetKilograms {
        // Just under the boundary is the lower category.
        let target = boundary - 0.05
        crossings.append(
          BMICrossing(
            from: category, to: below, kilograms: target,
            projectedOn: forecastDate(reaching: target, isLoss: true)))
      } else if !goal.isLoss, boundary > current, boundary <= goal.targetKilograms {
        crossings.append(
          BMICrossing(
            from: below, to: category, kilograms: boundary,
            projectedOn: forecastDate(reaching: boundary, isLoss: false)))
      }
    }
    return goal.isLoss
      ? crossings.sorted { $0.kilograms > $1.kilograms }
      : crossings.sorted { $0.kilograms < $1.kilograms }
  }
}
