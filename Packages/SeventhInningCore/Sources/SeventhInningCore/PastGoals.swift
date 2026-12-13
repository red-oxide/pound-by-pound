// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// A goal you've finished or replaced, kept with how it went.
public struct GoalRecord: Codable, Identifiable, Equatable, Sendable {
  public struct ReachedMilestone: Codable, Equatable, Sendable {
    public let title: String
    public let kilograms: Double
    public let reachedOn: Date?
  }

  public var id = UUID()
  public let goal: Goal
  public let endedOn: Date
  /// Where you were when it ended, by the progress basis then in use.
  public let endKilograms: Double?
  public let reached: Bool
  public let milestones: [ReachedMilestone]

  public init(
    goal: Goal, endedOn: Date, endKilograms: Double?, reached: Bool,
    milestones: [ReachedMilestone]
  ) {
    self.goal = goal
    self.endedOn = endedOn
    self.endKilograms = endKilograms
    self.reached = reached
    self.milestones = milestones
  }

  /// The goal as it stands in `analysis`, ending now. Nil when nothing was weighed
  /// since it started, as there's nothing to remember.
  public init?(goal: Goal, analysis: WeightAnalysis, unit: WeightUnit, endedOn: Date = .now) {
    guard let end = analysis.currentKilograms,
      analysis.daily.contains(where: { $0.date >= goal.startDate })
    else { return nil }
    self.init(
      goal: goal, endedOn: endedOn, endKilograms: end,
      reached: analysis.milestones.last?.isReached ?? false,
      milestones: analysis.milestones.map {
        ReachedMilestone(
          title: $0.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit),
          kilograms: $0.targetKilograms, reachedOn: $0.reachedOn)
      })
  }

  /// Days from the start to the end, or to reaching the goal.
  public var days: Int {
    let end = milestones.last?.reachedOn ?? endedOn
    return max(Int((end.timeIntervalSince(goal.startDate) / 86_400).rounded()), 0)
  }

  public var changeKilograms: Double? { endKilograms.map { $0 - goal.startKilograms } }
}
