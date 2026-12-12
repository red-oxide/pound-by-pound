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
          Picker("Track progress by", selection: $model.progressBasis) {
            Text("Trend weight").tag(ProgressBasis.trend)
            Text("Scale reading").tag(ProgressBasis.scale)
          }
        } header: {
          Text("Progress")
        } footer: {
          Text(
            "Sets the big number on Today, your progress toward the goal, when milestones count as reached, and the widgets. Trend weight smooths out day-to-day swings; scale reading uses each weigh-in as it is. Forecasts use your weigh-ins either way."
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
          Picker("Shape", selection: $model.forecastModel) {
            Text("Straight line").tag(ForecastModel.line)
            Text("Weighted line").tag(ForecastModel.weightedLine)
            Text("Slowing").tag(ForecastModel.slowing)
            Text("Curve").tag(ForecastModel.curve)
          }
          Picker("Window", selection: $model.projectionWindowDays) {
            Text("2 weeks").tag(14)
            Text("4 weeks").tag(28)
            Text("8 weeks").tag(56)
            Text("12 weeks").tag(90)
            Text("6 months").tag(182)
            Text("1 year").tag(365)
            Text("Since start").tag(WeightAnalysis.sinceStartWindow)
          }
        } header: {
          Text("Forecast")
        } footer: {
          Text(forecastFooter)
        }

        Section {
          Picker("Smoothing", selection: $model.trendSmoothing) {
            Text("Light").tag(TrendSmoothing.light)
            Text("Medium").tag(TrendSmoothing.medium)
            Text("Heavy").tag(TrendSmoothing.heavy)
            Text("7-day average").tag(TrendSmoothing.sevenDay)
          }
        } header: {
          Text("Trend weight")
        } footer: {
          Text(smoothingFooter)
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

  private var forecastFooter: String {
    let shape =
      switch model.forecastModel {
      case .line:
        "A straight line through your weigh-ins: the same change every week."
      case .weightedLine:
        "A straight line that counts your latest weigh-ins more than older ones, so it picks up a change in pace sooner."
      case .slowing:
        "The same percentage of your weight every week, so the pace eases as you get lighter. Usually the most realistic for a long goal."
      case .curve:
        "A curve that bends with how your pace has been changing. Needs two weeks of weigh-ins, and works best with a longer window."
      }
    return
      "\(shape) The window is how far back it looks: shorter reacts faster, longer is steadier."
  }

  private var smoothingFooter: String {
    switch model.trendSmoothing {
    case .light: "Follows the scale closely: each weigh-in moves the trend 20% of the way to it."
    case .medium: "Each weigh-in moves the trend 10% of the way to it."
    case .heavy:
      "Very steady: each weigh-in moves the trend 5% of the way to it, so it's slow to show change."
    case .sevenDay: "The plain average of your last 7 days of weigh-ins."
    }
  }
}
