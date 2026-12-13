// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import Foundation

/// Settings that follow you to a new phone or a reinstall: kept in UserDefaults and
/// mirrored to iCloud key-value storage. Weigh-ins don't need this; they live in Apple
/// Health, which syncs itself.
final class SyncedSettings {
  let keys: Set<String>
  private let defaults: UserDefaults
  private let cloud = NSUbiquitousKeyValueStore.default

  init(keys: Set<String>, defaults: UserDefaults = .standard) {
    self.keys = keys
    self.defaults = defaults
    cloud.synchronize()
    pullFromCloud(keys)
  }

  /// Saves a setting here and in iCloud; nil removes it from both.
  func set(_ value: Any?, forKey key: String) {
    if let value {
      defaults.set(value, forKey: key)
    } else {
      defaults.removeObject(forKey: key)
    }
    guard keys.contains(key) else { return }
    if let value {
      cloud.set(value, forKey: key)
    } else {
      cloud.removeObject(forKey: key)
    }
  }

  /// iCloud wins where it has a value, so a new phone picks up your goal. A value
  /// only this phone has (from before syncing existed) goes up to iCloud instead.
  func pullFromCloud(_ changed: some Sequence<String>) {
    for key in changed where keys.contains(key) {
      if let value = cloud.object(forKey: key) {
        defaults.set(value, forKey: key)
      } else if let local = defaults.object(forKey: key) {
        cloud.set(local, forKey: key)
      }
    }
  }

  /// Calls `onChange` with the keys another device changed.
  func observe(_ onChange: @escaping @MainActor (Set<String>) -> Void) {
    NotificationCenter.default.addObserver(
      forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud,
      queue: .main
    ) { [weak self] note in
      guard let self else { return }
      let changed = Set(
        note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? [])
      for key in changed.intersection(keys) {
        if let value = cloud.object(forKey: key) {
          defaults.set(value, forKey: key)
        } else {
          defaults.removeObject(forKey: key)
        }
      }
      MainActor.assumeIsolated { onChange(changed.intersection(self.keys)) }
    }
  }
}
