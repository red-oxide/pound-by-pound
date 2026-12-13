// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// How long you've been lifting, which sets how fast a bulk should go. From Iraki et al.
/// (2019), Nutrition Recommendations for Bodybuilders in the Off-Season: about 0.25 to
/// 0.5% of body weight a week for newer lifters, slower for advanced ones, so more of
/// the gain is muscle.
public enum BulkExperience: String, Codable, CaseIterable, Identifiable, Sendable {
  /// Up to about two years of steady training.
  case newer
  /// Several years of steady training.
  case experienced

  public var id: String { rawValue }

  public static let source = "Iraki et al. (2019), Sports 7(7):154"

  public var title: String {
    switch self {
    case .newer: "Newer lifter (under 2 years)"
    case .experienced: "Experienced lifter"
    }
  }

  /// Recommended gain, in percent of body weight a week.
  public var weeklyPercent: ClosedRange<Double> {
    switch self {
    case .newer: 0.25...0.5
    case .experienced: 0.1...0.25
    }
  }
}

/// How a bulk's pace compares with the recommended range.
public struct BulkPace: Equatable, Sendable {
  public enum Verdict: Equatable, Sendable {
    case slow, onPace, fast
  }

  /// The trend's change over the last four weeks, in percent of the starting weight a week.
  public let weeklyPercent: Double
  public let recommended: ClosedRange<Double>
  public let verdict: Verdict
}

extension Goal {
  public var isBulk: Bool { bulk != nil }

  /// The recommended range of weights `weeks` after the start, gaining at the bulk's
  /// recommended pace.
  public func bulkRange(atWeeks weeks: Double) -> ClosedRange<Double>? {
    guard let bulk, weeks >= 0 else { return nil }
    let low = startKilograms * (1 + bulk.weeklyPercent.lowerBound / 100 * weeks)
    let high = startKilograms * (1 + bulk.weeklyPercent.upperBound / 100 * weeks)
    return low...high
  }
}

extension WeightAnalysis {
  /// For a bulk: the trend's pace over the last four weeks against the recommended range.
  /// Nil until there are four weeks of trend.
  public func bulkPace(goal: Goal, days: Int = 28) -> BulkPace? {
    guard let bulk = goal.bulk, let last = trend.last?.value,
      let earlier = trendKilograms(daysBeforeLatest: days), goal.startKilograms > 0
    else { return nil }
    let weekly = (last - earlier) / goal.startKilograms * 100 / (Double(days) / 7)
    let range = bulk.weeklyPercent
    let verdict: BulkPace.Verdict =
      weekly < range.lowerBound ? .slow : weekly > range.upperBound ? .fast : .onPace
    return BulkPace(weeklyPercent: weekly, recommended: range, verdict: verdict)
  }
}
