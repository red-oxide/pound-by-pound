// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct OnboardingView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      List {
        Section {
          Label("Reads every weigh-in from Apple Health", systemImage: "heart.text.square")
          Label(
            "Milestones as percentages of your goal or body weight", systemImage: "flag.checkered")
          Label(
            "Projects when you'll hit each one from your recent trend",
            systemImage: "chart.line.downtrend.xyaxis")
        }

        Section {
          ScaleSetupSteps()
        } header: {
          Text("Smart scale setup")
        }

        Section {
          if model.healthConnected {
            Label("Apple Health connected", systemImage: "checkmark.circle.fill")
              .foregroundStyle(.green)
            if let latest = model.latestKilograms {
              Text("Latest weigh-in: \(model.unit.format(latest))")
            }
          } else {
            Button {
              Task { await model.connectHealth() }
            } label: {
              Label("Connect Apple Health", systemImage: "heart.fill")
            }
          }
        }

        Section {
          NavigationLink("Set your goal") {
            GoalEditorView(
              existing: nil, unit: model.unit, suggestedStartKilograms: model.latestKilograms)
          }
          .disabled(!model.healthConnected)
        }
      }
      .navigationTitle("Pound by Pound")
    }
  }
}

/// How to get a smart scale's weigh-ins here: through its own app's Apple Health sync.
struct ScaleSetupSteps: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("1. Open your smart scale's app and find its Apple Health option in its settings.")
      Text("2. Turn on syncing for Weight, Body Fat Percentage, Lean Body Mass and BMI.")
      Text(
        "3. Weigh in once with the scale's app open; new weigh-ins then show up here automatically."
      )
    }
    .font(.callout)
  }
}
