// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SwiftUI
import UIKit
import UserNotifications

@main
struct SeventhInningApp: App {
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(appDelegate.model)
    }
  }
}

@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  let model = AppModel()

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    // HealthKit background delivery needs the observer query registered at launch.
    model.startBackgroundObservation()
    return true
  }

  /// Health can't be read while the phone is locked; refresh once it's unlocked if a
  /// background delivery came in meanwhile, so the widgets catch up too.
  func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
    Task { await model.protectedDataDidBecomeAvailable() }
  }

  /// Show milestone notifications even while the app is open.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .sound]
  }
}
