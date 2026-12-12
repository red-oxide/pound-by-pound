// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var confirmingReset = false

  var body: some View {
    @Bindable var model = model
    NavigationStack {
      Form {
        Section("Units") {
          Picker("Weight", selection: $model.unit) {
            Text("Pounds").tag(WeightUnit.pounds)
            Text("Kilograms").tag(WeightUnit.kilograms)
          }
          .pickerStyle(.segmented)
        }

        Section {
          ChoicePicker(
            title: "Track progress by", selection: $model.progressBasis,
            options: ProgressBasis.allCases.map {
              .init(value: $0, title: $0.title, explanation: $0.explanation)
            })
        } header: {
          Text("Progress")
        } footer: {
          Text(
            "Sets the big number on Today, your progress toward the goal, when milestones count as reached, and the widgets."
          )
        }

        if let goal = model.goal {
          Section("Goal") {
            LabeledContent(
              "Start",
              value:
                "\(model.unit.format(goal.startKilograms)) on \(goal.startDate.formatted(date: .abbreviated, time: .omitted))"
            )
            LabeledContent("Goal", value: model.unit.format(goal.targetKilograms))
            if let target = goal.targetDate {
              LabeledContent("By", value: target.formatted(date: .abbreviated, time: .omitted))
            }
            NavigationLink("Edit goal & milestones") {
              GoalEditorView(existing: goal, unit: model.unit, suggestedStartKilograms: nil)
            }
          }
        }

        Section {
          ChoicePicker(
            title: "Shape", selection: $model.forecastModel,
            options: ForecastModel.allCases.map {
              .init(value: $0, title: $0.title, explanation: $0.explanation)
            })
          ChoicePicker(
            title: "Window", selection: $model.projectionWindowDays,
            options: ForecastWindow.all.map {
              .init(value: $0.days, title: $0.title, explanation: $0.explanation)
            })
        } header: {
          Text("Forecast")
        } footer: {
          Text(
            "\(model.forecastModel.explanation) The window is how far back it looks: shorter reacts faster, longer is steadier."
          )
        }

        Section {
          ChoicePicker(
            title: "Smoothing", selection: $model.trendSmoothing,
            options: TrendSmoothing.allCases.map {
              .init(value: $0, title: $0.title, explanation: $0.explanation)
            })
        } header: {
          Text("Trend weight")
        } footer: {
          Text(model.trendSmoothing.explanation)
        }

        Section {
          LabeledContent(
            "Apple Health", value: model.healthConnected ? "Connected" : "Not connected")
          if !model.healthConnected {
            Button("Connect Apple Health") { Task { await model.connectHealth() } }
          }
          Button("Sync now") { Task { await model.refresh() } }
            .disabled(model.isLoading)
          ScaleSetupSteps()
        } header: {
          Text("Smart scale & Apple Health")
        } footer: {
          Text(
            "To change what this app can read, open the Health app → your profile → Apps → 7th Inning."
          )
        }

        Section {
          Button("Clear goal", role: .destructive) { confirmingReset = true }
        }
      }
      .navigationTitle("Settings")
      .confirmationDialog(
        "Clear your goal and milestones?", isPresented: $confirmingReset, titleVisibility: .visible
      ) {
        Button("Clear goal", role: .destructive) { model.updateGoal(nil) }
      } message: {
        Text("Your weigh-ins stay in Apple Health.")
      }
    }
  }
}
