// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// Made-up weigh-ins for trying the app without a scale or Health data: about five
/// months of mornings losing weight at a slowing pace, with day-to-day noise, skipped
/// days, body fat, lean mass and BMI. The same every time, ending on `today`.
public enum SampleData {
  public static let sourceName = "Sample data"
  /// 1.83 m, for BMI: the samples start overweight and the goal is in the healthy
  /// range, so the forecast shows a category change.
  static let heightSquared = 1.83 * 1.83
  static let days = 150

  public static func samples(endingOn today: Date = .now, calendar: Calendar = .current)
    -> [WeightSample]
  {
    var random = SplitMix(seed: 7)
    let lastDay = calendar.startOfDay(for: today)
    let startKilograms = 98.0
    let startFat = startKilograms * 0.31
    var result: [WeightSample] = []
    for day in 0..<days {
      // Skip about one morning in seven, but never today, so the latest reading is fresh.
      if day < days - 1, random.next() < 0.14 { continue }
      guard
        let date = calendar.date(byAdding: .day, value: day - (days - 1), to: lastDay)?
          .addingTimeInterval(6.5 * 3_600 + random.next() * 3_600)
      else { continue }
      // About 1.2 lb a week at first, easing off.
      let lost = 16 * (1 - exp(-Double(day) / 200))
      let water = (random.next() + random.next() - 1) * 0.6
      let kilograms = startKilograms - lost + water
      let fat = startFat - 0.75 * lost
      let fatPercent = fat / kilograms * 100 + (random.next() - 0.5) * 0.8
      result.append(
        WeightSample(
          date: date,
          kilograms: round(kilograms * 10) / 10,
          bodyFatPercent: round(fatPercent * 10) / 10,
          leanKilograms: round(kilograms * (1 - fatPercent / 100) * 10) / 10,
          bmi: round(kilograms / heightSquared * 10) / 10,
          sourceName: sourceName))
    }
    return result
  }

  /// A goal to go with the samples: from the first weigh-in down to 180 lb.
  public static func goal(for samples: [WeightSample], calendar: Calendar = .current) -> Goal? {
    guard let first = samples.first else { return nil }
    return Goal(
      startDate: calendar.startOfDay(for: first.date),
      startKilograms: first.kilograms,
      targetKilograms: 180 * WeightUnit.kilogramsPerPound)
  }
}

/// A small, seeded random number generator, so the samples never change.
struct SplitMix {
  private var state: UInt64
  init(seed: UInt64) { state = seed }

  /// The next number in 0..<1.
  mutating func next() -> Double {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    z ^= z >> 31
    return Double(z >> 11) / Double(1 << 53)
  }
}
