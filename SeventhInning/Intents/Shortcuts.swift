// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import AppIntents
import Foundation
import SeventhInningCore

/// "Log my weight in Pound by Pound": saves a weight to Apple Health without opening
/// the app.
struct LogWeightIntent: AppIntent {
  static let title: LocalizedStringResource = "Log Weight"
  static let description = IntentDescription(
    "Saves a weight to the Health app, where Pound by Pound picks it up.")

  @Parameter(
    title: "Weight",
    requestValueDialog: IntentDialog("What do you weigh?"))
  var weight: Measurement<UnitMass>

  static var parameterSummary: some ParameterSummary {
    Summary("Log \(\.$weight)")
  }

  func perform() async throws -> some IntentResult & ProvidesDialog {
    let kilograms = weight.converted(to: .kilograms).value
    guard kilograms > 20, kilograms < 400 else {
      throw $weight.needsValueError("That doesn't look like a weight. What do you weigh?")
    }
    try await HealthKitService().saveWeight(kilograms: kilograms, date: .now)
    let unit = SnapshotStore.load()?.unit ?? .localeDefault
    return .result(dialog: "Logged \(unit.format(kilograms)).")
  }
}

/// "How far to my goal in Pound by Pound": where you are, read from the same summary the
/// widgets use.
struct ProgressIntent: AppIntent {
  static let title: LocalizedStringResource = "Goal Progress"
  static let description = IntentDescription(
    "Tells you where you are, how far you've come and your next milestone.")

  func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
    guard let s = SnapshotStore.load() else {
      let text = "Open Pound by Pound and set a goal first."
      return .result(value: text, dialog: "\(text)")
    }
    let unit = s.unit
    var text =
      "You're at \(unit.format(s.currentKilograms)), \(Int((s.progress * 100).rounded()))% of the way to \(unit.format(s.targetKilograms)), \(BodyWeightPercent.format(s.bodyWeightChangePercent)) body weight since you started."
    if s.remainingKilograms == 0 {
      text += " You've reached your goal!"
    } else if let title = s.nextMilestoneTitle {
      text += " Next milestone: \(title)"
      if let date = s.nextMilestoneProjected {
        text += ", around \(date.formatted(.dateTime.month(.wide).day()))"
      }
      text += "."
    }
    return .result(value: text, dialog: "\(text)")
  }
}

/// The phrases Siri and Spotlight know without any setup.
struct PoundByPoundShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: LogWeightIntent(),
      phrases: [
        "Log my weight in \(.applicationName)",
        "Add a weigh-in to \(.applicationName)",
        "Record my weight with \(.applicationName)",
      ],
      shortTitle: "Log Weight",
      systemImageName: "scalemass")
    AppShortcut(
      intent: ProgressIntent(),
      phrases: [
        "How far to my goal in \(.applicationName)",
        "My progress in \(.applicationName)",
        "How am I doing in \(.applicationName)",
      ],
      shortTitle: "Goal Progress",
      systemImageName: "flag.checkered")
  }
}
