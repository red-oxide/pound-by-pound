// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

/// A time of day as minutes after midnight, for a time picker.
private func minutesBinding(_ minutes: Binding<Int>) -> Binding<Date> {
  Binding(
    get: {
      Calendar.current.date(
        bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0,
        of: .now) ?? .now
    },
    set: { date in
      let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
      minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    })
}

struct SettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var confirmingReset = false
  @State private var showingExport = false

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
            title: "Track progress by", intro: ProgressBasis.intro,
            selection: $model.progressBasis,
            options: ProgressBasis.allCases.map { basis in
              .init(
                value: basis, title: basis.title, explanation: basis.explanation,
                detail: { model.previewGoalDate(basis: basis) })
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
            NavigationLink("Start a new goal") {
              GoalEditorView(
                existing: nil, unit: model.unit, suggestedStartKilograms: model.latestKilograms)
            }
          }
        }

        Section {
          ChoicePicker(
            title: "Future pace", intro: ForecastModel.intro,
            selection: $model.forecastModel,
            options: ForecastModel.allCases.map { shape in
              .init(
                value: shape, title: shape.title, explanation: shape.explanation,
                detail: { model.previewGoalDate(model: shape) })
            })
          ChoicePicker(
            title: "Learn pace from", intro: ForecastWindow.intro,
            selection: $model.projectionWindowDays,
            options: ForecastWindow.all.map { window in
              .init(
                value: window.days, title: window.title, explanation: window.explanation,
                detail: { model.previewGoalDate(window: window.days) })
            })
        } header: {
          Text("Forecast")
        } footer: {
          Text(
            "How the milestone dates are worked out. Each choice shows the goal date it would give you."
          )
        }

        Section {
          ChoicePicker(
            title: "Follows the scale", intro: TrendSmoothing.intro,
            selection: $model.trendSmoothing,
            options: TrendSmoothing.allCases.map { smoothing in
              .init(
                value: smoothing, title: smoothing.title, explanation: smoothing.explanation,
                detail: { model.previewGoalDate(smoothing: smoothing) })
            })
        } header: {
          Text("Trend weight")
        } footer: {
          Text("How quickly trend weight follows each weigh-in.")
        }

        if model.isSampleMode {
          Section {
            Button("Use my own data") { Task { await model.endSampleMode() } }
          } header: {
            Text("Sample data")
          } footer: {
            Text("You're trying the app with made-up weigh-ins. Your own goal is kept.")
          }
        }

        Section {
          Toggle("Weigh-in reminder", isOn: $model.reminderOn)
          if model.reminderOn {
            DatePicker(
              "Time", selection: minutesBinding($model.reminderMinutes),
              displayedComponents: .hourAndMinute)
          }
          Toggle("Weekly summary", isOn: $model.weeklyOn)
          if model.weeklyOn {
            Picker("Day", selection: $model.weeklyDay) {
              ForEach(1...7, id: \.self) { weekday in
                Text(Calendar.current.weekdaySymbols[weekday - 1]).tag(weekday)
              }
            }
            DatePicker(
              "Time", selection: minutesBinding($model.weeklyMinutes),
              displayedComponents: .hourAndMinute)
          }
        } header: {
          Text("Reminders")
        } footer: {
          Text(
            "The reminder only comes on days you haven't weighed in yet. The summary shows your week's change, your body weight change since the start, and your next milestone."
          )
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
            "To change what this app can read, open the Health app → your profile → Apps → Pound by Pound."
          )
        }

        Section {
          Button {
            showingExport = true
          } label: {
            Label("Export or email your data", systemImage: "square.and.arrow.up")
          }
        } footer: {
          Text("A PDF report with charts, or a spreadsheet, for any dates.")
        }

        if !model.isSampleMode {
          PregnancySection()
        }

        if !model.pastGoals.isEmpty {
          Section {
            NavigationLink {
              PastGoalsView()
            } label: {
              LabeledContent("Past goals", value: "\(model.pastGoals.count)")
            }
          }
        }

        Section {
          Button("Clear goal", role: .destructive) { confirmingReset = true }
        }

        // Feedback and About always come last.
        ReportSection()

        Section {
          NavigationLink {
            AboutView()
          } label: {
            Label("About \(AppInfo.name)", systemImage: "info.circle")
          }
        }
      }
      .navigationTitle("Settings")
      .sheet(isPresented: $showingExport) { ExportView() }
      .confirmationDialog(
        "Clear your goal and milestones?", isPresented: $confirmingReset, titleVisibility: .visible
      ) {
        Button("Clear goal", role: .destructive) { model.replaceGoal(with: nil) }
      } message: {
        Text("It's kept in Past goals. Your weigh-ins stay in Apple Health.")
      }
    }
  }
}
