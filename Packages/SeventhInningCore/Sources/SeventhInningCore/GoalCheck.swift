// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// Gentle warnings about a goal: a target date that needs a fast pace, or a goal
/// weight below the healthy BMI range. They never block saving.
public enum GoalCheck: Equatable, Sendable {
  /// The target date needs this many kilograms a week, more than `limit`.
  case fastPace(kilogramsPerWeek: Double, limit: Double)
  /// The goal weight's BMI is below the healthy range (18.5).
  case belowHealthyBMI(bmi: Double)
  /// A bulk's target date needs more than its recommended weekly gain, in percent of
  /// body weight a week.
  case fastBulk(percentPerWeek: Double, limit: Double)

  /// The fastest pace usually advised: 2 lb a week, or 1% of body weight a week
  /// for people heavier than 200 lb.
  public static func paceLimit(startKilograms: Double) -> Double {
    max(2 * WeightUnit.kilogramsPerPound, startKilograms * 0.01)
  }

  public static func checks(for goal: Goal, heightSquared: Double? = nil) -> [GoalCheck] {
    var result: [GoalCheck] = []
    if goal.isLoss, let targetDate = goal.targetDate {
      let weeks = targetDate.timeIntervalSince(goal.startDate) / (7 * 86_400)
      let limit = paceLimit(startKilograms: goal.startKilograms)
      if weeks > 0 {
        let pace = abs(goal.totalChange) / weeks
        if pace > limit { result.append(.fastPace(kilogramsPerWeek: pace, limit: limit)) }
      }
    }
    if let bulk = goal.bulk, !goal.isLoss, let targetDate = goal.targetDate {
      let weeks = targetDate.timeIntervalSince(goal.startDate) / (7 * 86_400)
      if weeks > 0 {
        let percent = goal.totalChange / goal.startKilograms * 100 / weeks
        let limit = bulk.weeklyPercent.upperBound
        if percent > limit { result.append(.fastBulk(percentPerWeek: percent, limit: limit)) }
      }
    }
    if let heightSquared, heightSquared > 0 {
      let bmi = goal.targetKilograms / heightSquared
      if bmi < BMICategory.healthy.lowerBound { result.append(.belowHealthyBMI(bmi: bmi)) }
    }
    return result
  }
}
