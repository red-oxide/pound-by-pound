// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// What the widgets show. The app writes it to the shared App Group after every refresh,
/// because a widget can't count on reading Health data while the phone is locked.
public struct ProgressSnapshot: Codable, Equatable, Sendable {
  public var updated: Date
  public var unit: WeightUnit
  public var isLoss: Bool
  public var startKilograms: Double
  public var targetKilograms: Double
  public var currentKilograms: Double
  public var nextMilestoneTitle: String?
  public var nextMilestoneKilograms: Double?
  public var nextMilestoneProjected: Date?
  public var goalProjected: Date?
  public var milestonesReached: Int
  public var milestonesTotal: Int
  /// Set during a pregnancy, which the widgets show instead of the goal.
  public var pregnancy: PregnancySnapshot?

  public init(
    updated: Date, unit: WeightUnit, isLoss: Bool,
    startKilograms: Double, targetKilograms: Double, currentKilograms: Double,
    nextMilestoneTitle: String?, nextMilestoneKilograms: Double?, nextMilestoneProjected: Date?,
    goalProjected: Date?, milestonesReached: Int, milestonesTotal: Int,
    pregnancy: PregnancySnapshot? = nil
  ) {
    self.updated = updated
    self.unit = unit
    self.isLoss = isLoss
    self.startKilograms = startKilograms
    self.targetKilograms = targetKilograms
    self.currentKilograms = currentKilograms
    self.nextMilestoneTitle = nextMilestoneTitle
    self.nextMilestoneKilograms = nextMilestoneKilograms
    self.nextMilestoneProjected = nextMilestoneProjected
    self.goalProjected = goalProjected
    self.milestonesReached = milestonesReached
    self.milestonesTotal = milestonesTotal
    self.pregnancy = pregnancy
  }

  /// 0...1 of the way from start to goal.
  public var progress: Double {
    let total = targetKilograms - startKilograms
    guard total != 0 else { return 1 }
    return min(max((currentKilograms - startKilograms) / total, 0), 1)
  }

  /// Signed kilograms still to go (zero once the goal is reached).
  public var remainingKilograms: Double {
    let remaining = targetKilograms - currentKilograms
    return (isLoss ? remaining < 0 : remaining > 0) ? remaining : 0
  }

  /// During a pregnancy, with or without a goal: the pregnancy, and the goal (paused) if
  /// there is one.
  public init?(
    pregnancy: Pregnancy, goal: Goal?, analysis: WeightAnalysis, unit: WeightUnit,
    now: Date = .now
  ) {
    guard let current = analysis.currentKilograms else { return nil }
    if let goal {
      self.init(goal: goal, analysis: analysis, unit: unit, now: now)
    } else {
      self.init(
        updated: now, unit: unit, isLoss: false,
        startKilograms: pregnancy.prePregnancyKilograms,
        targetKilograms: pregnancy.prePregnancyKilograms, currentKilograms: current,
        nextMilestoneTitle: nil, nextMilestoneKilograms: nil, nextMilestoneProjected: nil,
        goalProjected: nil, milestonesReached: 0, milestonesTotal: 0)
    }
    let range = pregnancy.recommendedGain(at: now)
    self.pregnancy = PregnancySnapshot(
      week: pregnancy.weekNumber(at: now), dueDate: pregnancy.dueDate,
      gainKilograms: pregnancy.gain(at: current),
      recommendedLow: range?.lowerBound, recommendedHigh: range?.upperBound)
  }

  public init?(goal: Goal, analysis: WeightAnalysis, unit: WeightUnit, now: Date = .now) {
    guard let current = analysis.currentKilograms else { return nil }
    let next = analysis.nextMilestone
    self.init(
      updated: now,
      unit: unit,
      isLoss: goal.isLoss,
      startKilograms: goal.startKilograms,
      targetKilograms: goal.targetKilograms,
      currentKilograms: current,
      nextMilestoneTitle: next?.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit),
      nextMilestoneKilograms: next?.targetKilograms,
      nextMilestoneProjected: next?.projectedOn,
      goalProjected: analysis.milestones.last?.projectedOn,
      milestonesReached: analysis.milestones.filter(\.isReached).count,
      milestonesTotal: analysis.milestones.count
    )
  }
}

/// Reads and writes the snapshot in the App Group shared by the app and its widgets.
public enum SnapshotStore {
  public static let appGroup = "group.org.red-oxide.7th-inning"
  private static let key = "progressSnapshot"

  private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

  public static func load() -> ProgressSnapshot? {
    guard let data = defaults?.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(ProgressSnapshot.self, from: data)
  }

  public static func save(_ snapshot: ProgressSnapshot?) {
    if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
      defaults?.set(data, forKey: key)
    } else {
      defaults?.removeObject(forKey: key)
    }
  }
}

/// A pregnancy as the widgets show it.
public struct PregnancySnapshot: Codable, Equatable, Sendable {
  public var week: Int
  public var dueDate: Date
  public var gainKilograms: Double
  public var recommendedLow: Double?
  public var recommendedHigh: Double?

  public init(
    week: Int, dueDate: Date, gainKilograms: Double, recommendedLow: Double?,
    recommendedHigh: Double?
  ) {
    self.week = week
    self.dueDate = dueDate
    self.gainKilograms = gainKilograms
    self.recommendedLow = recommendedLow
    self.recommendedHigh = recommendedHigh
  }
}
