// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation
import HealthKit
import SeventhInningCore

/// Reads and writes body mass in Apple Health.
///
/// Smart scales rarely have a public API; their own apps write every weigh-in (weight, body fat %,
/// BMI, lean body mass) to Apple Health, and this app reads it from there.
final class HealthKitService: @unchecked Sendable {
  private let store = HKHealthStore()
  private let bodyMass = HKQuantityType(.bodyMass)
  private let bodyFat = HKQuantityType(.bodyFatPercentage)
  private let leanMass = HKQuantityType(.leanBodyMass)
  private let bmi = HKQuantityType(.bodyMassIndex)
  private let kilogram = HKUnit.gramUnit(with: .kilo)
  private var observerQuery: HKObserverQuery?

  static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  func requestAuthorization() async throws {
    try await store.requestAuthorization(
      toShare: [bodyMass], read: [bodyMass, bodyFat, leanMass, bmi])
  }

  /// All weight samples (oldest first), each matched with the body fat, lean mass and BMI
  /// readings taken within two minutes of it, which is how scale apps write one weigh-in.
  func fetchSamples(since start: Date? = nil) async throws -> [WeightSample] {
    let predicate = start.map { HKQuery.predicateForSamples(withStart: $0, end: nil) }
    let massSamples = try await samples(of: bodyMass, predicate: predicate)
    // The others are optional: a denied permission shouldn't block weights.
    let fatSamples = (try? await samples(of: bodyFat, predicate: predicate)) ?? []
    let leanSamples = (try? await samples(of: leanMass, predicate: predicate)) ?? []
    let bmiSamples = (try? await samples(of: bmi, predicate: predicate)) ?? []

    var fat = Matcher(fatSamples)
    var lean = Matcher(leanSamples)
    var index = Matcher(bmiSamples)
    let ownBundle = Bundle.main.bundleIdentifier

    return massSamples.map { sample in
      let source = sample.sourceRevision.source
      return WeightSample(
        id: sample.uuid,
        date: sample.startDate,
        kilograms: sample.quantity.doubleValue(for: kilogram),
        bodyFatPercent: fat.match(sample.startDate).map {
          $0.quantity.doubleValue(for: .percent()) * 100
        },
        leanKilograms: lean.match(sample.startDate).map { $0.quantity.doubleValue(for: kilogram) },
        bmi: index.match(sample.startDate).map { $0.quantity.doubleValue(for: .count()) },
        sourceName: source.name,
        isFromThisApp: source.bundleIdentifier == ownBundle
      )
    }
  }

  private func samples(of type: HKQuantityType, predicate: NSPredicate?) async throws
    -> [HKQuantitySample]
  {
    let query = HKSampleQueryDescriptor(
      predicates: [.quantitySample(type: type, predicate: predicate)],
      sortDescriptors: [SortDescriptor(\HKQuantitySample.startDate, order: .forward)]
    )
    return try await query.result(for: store)
  }

  func saveWeight(kilograms: Double, date: Date) async throws {
    let quantity = HKQuantity(unit: kilogram, doubleValue: kilograms)
    let sample = HKQuantitySample(type: bodyMass, quantity: quantity, start: date, end: date)
    try await store.save(sample)
  }

  /// Only samples this app wrote can be deleted; Health refuses the rest.
  func deleteWeight(id: UUID) async throws {
    _ = try await store.deleteObjects(of: bodyMass, predicate: HKQuery.predicateForObject(with: id))
  }

  /// Calls `onChange` whenever a new weight lands in Health, including while the app is in
  /// the background (e.g. right after you step on the scale and its app syncs).
  func observeWeightChanges(_ onChange: @escaping @Sendable () async -> Void) {
    guard observerQuery == nil else { return }
    let query = HKObserverQuery(sampleType: bodyMass, predicate: nil) { _, completion, error in
      guard error == nil else {
        completion()
        return
      }
      Task {
        await onChange()
        completion()
      }
    }
    observerQuery = query
    store.execute(query)
    store.enableBackgroundDelivery(for: bodyMass, frequency: .immediate) { _, _ in }
  }
}

/// Walks a date-sorted list alongside weight samples (also sorted) and finds the
/// reading closest in time, within two minutes.
private struct Matcher {
  private let samples: [HKQuantitySample]
  private var index = 0

  init(_ samples: [HKQuantitySample]) {
    self.samples = samples
  }

  mutating func match(_ date: Date) -> HKQuantitySample? {
    guard !samples.isEmpty else { return nil }
    while index + 1 < samples.count, samples[index + 1].startDate <= date {
      index += 1
    }
    return samples[index...].prefix(2)
      .filter { abs($0.startDate.timeIntervalSince(date)) <= 120 }
      .min { abs($0.startDate.timeIntervalSince(date)) < abs($1.startDate.timeIntervalSince(date)) }
  }
}
