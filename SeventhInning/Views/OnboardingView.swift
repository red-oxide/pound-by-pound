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
            } else if !model.isLoading {
              NoWeighInsHelp()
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

        Section {
          Button {
            model.startSampleMode()
          } label: {
            Label("Try with sample data", systemImage: "sparkles")
          }
        } footer: {
          Text(
            "Explore the app with five months of made-up weigh-ins and a goal. Nothing is read from or written to Apple Health, and you can switch to your own data at any time."
          )
        }

        Section {
          HealthDisclaimer()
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

/// Why no weigh-ins might show up, and what to check.
struct NoWeighInsHelp: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("No weigh-ins found yet.").font(.subheadline.weight(.semibold))
      Text(
        "If you have weighed in, check that this app can read Weight: open the Health app, tap your profile, then Apps, then Pound by Pound, and turn on Weight. You can also set your goal now and add weights by hand."
      )
      .font(.footnote)
      .foregroundStyle(.secondary)
    }
  }
}

/// Forecasts are estimates, not medical advice.
struct HealthDisclaimer: View {
  var body: some View {
    Label {
      Text(
        "Pound by Pound shows estimates from your own weigh-ins. It isn't medical advice. Talk to a doctor before starting a weight-loss plan, especially if you're pregnant, under 18 or have a health condition."
      )
    } icon: {
      Image(systemName: "stethoscope")
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
  }
}
