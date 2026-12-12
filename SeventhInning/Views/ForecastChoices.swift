// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

// What each choice behind the milestone dates means, in one place, for the
// Settings pickers and the Milestones tab's explanation.

extension ProgressBasis {
  var title: String {
    switch self {
    case .trend: "Trend weight"
    case .scale: "Scale reading"
    }
  }

  var explanation: String {
    switch self {
    case .trend:
      "A milestone counts when your trend weight crosses it, so one light morning won't mark it early. Dates come about a week after the weigh-ins get there, while the trend catches up."
    case .scale:
      "A milestone counts the first time any weigh-in gets to it. Dates are when your weigh-ins should get there, so they come sooner, and a light morning can mark one early."
    }
  }
}

extension ForecastModel {
  var title: String {
    switch self {
    case .line: "Straight line"
    case .weightedLine: "Weighted line"
    case .slowing: "Slowing"
    case .curve: "Curve"
    }
  }

  var explanation: String {
    switch self {
    case .line:
      "The same change every week, from your pace over the window. Simple, but tends to promise the last milestones too early."
    case .weightedLine:
      "A straight line where recent weigh-ins count more, so it picks up a change in pace sooner. One flat week can push dates far out."
    case .slowing:
      "The same percentage of your weight every week, so the pace eases as you get lighter. Usually the most realistic for a long goal, with later dates for the last milestones."
    case .curve:
      "Bends with how your pace has been changing. If your pace is easing it levels off, and milestones past that point get no date. Needs two weeks of weigh-ins."
    }
  }
}

extension TrendSmoothing {
  var title: String {
    switch self {
    case .light: "Light"
    case .medium: "Medium"
    case .heavy: "Heavy"
    case .sevenDay: "7-day average"
    }
  }

  var explanation: String {
    switch self {
    case .light:
      "Each weigh-in moves the trend 20% of the way to it. Follows the scale closely; milestones by trend come sooner but can wobble."
    case .medium:
      "Each weigh-in moves the trend 10% of the way to it. A good balance for daily weigh-ins."
    case .heavy:
      "Each weigh-in moves the trend 5% of the way to it. Very steady, but slow to show change, so milestones by trend come later."
    case .sevenDay:
      "The plain average of your last 7 days of weigh-ins: easy to check by hand, about 3 days behind the scale."
    }
  }
}

/// The forecast windows offered in Settings.
struct ForecastWindow: Identifiable {
  let days: Int
  let title: String
  let explanation: String
  var id: Int { days }

  static let all = [
    ForecastWindow(
      days: 14, title: "2 weeks",
      explanation: "Reacts fastest to a change, but one odd week moves every date."),
    ForecastWindow(days: 28, title: "4 weeks", explanation: "Quick to follow a change in habits."),
    ForecastWindow(
      days: 56, title: "8 weeks", explanation: "Steady: one bad week barely moves the dates."),
    ForecastWindow(
      days: 90, title: "12 weeks", explanation: "Very steady; slow to reflect a new pace."),
    ForecastWindow(days: 182, title: "6 months", explanation: "Your long-run pace."),
    ForecastWindow(days: 365, title: "1 year", explanation: "Your pace over the past year."),
    ForecastWindow(
      days: WeightAnalysis.sinceStartWindow, title: "Since start",
      explanation: "Everything since your goal's start date: your average pace for this goal."),
  ]
}

/// A picker row: the choice's name with what it means beneath.
struct ChoiceRow: View {
  let title: String
  let explanation: String

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
      Text(explanation).font(.caption).foregroundStyle(.secondary)
    }
  }
}

/// A Settings row showing the current choice, opening a list of every choice with
/// what it means.
struct ChoicePicker<Value: Hashable>: View {
  struct Option {
    let value: Value
    let title: String
    let explanation: String
  }

  let title: String
  @Binding var selection: Value
  let options: [Option]

  var body: some View {
    NavigationLink {
      List {
        ForEach(options.indices, id: \.self) { index in
          let option = options[index]
          Button {
            selection = option.value
          } label: {
            HStack {
              ChoiceRow(title: option.title, explanation: option.explanation)
              Spacer()
              if option.value == selection {
                Image(systemName: "checkmark").foregroundStyle(.tint)
                  .accessibilityLabel("Chosen")
              }
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
    } label: {
      LabeledContent(title, value: options.first { $0.value == selection }?.title ?? "")
    }
  }
}

/// How milestone dates are worked out, with the current choices marked.
struct MilestoneDatesHelp: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(ProgressBasis.allCases) { basis in
            option(basis.title, basis.explanation, chosen: basis == model.progressBasis)
          }
        } header: {
          Text("When a milestone counts")
        }

        Section {
          ForEach(ForecastModel.allCases) { shape in
            option(shape.title, shape.explanation, chosen: shape == model.forecastModel)
          }
        } header: {
          Text("Forecast shape")
        } footer: {
          Text(
            "The forecast is fitted to your weigh-ins, and each milestone's date is when it reaches that weight."
          )
        }

        Section {
          ForEach(ForecastWindow.all) { window in
            option(
              window.title, window.explanation, chosen: window.days == model.projectionWindowDays)
          }
        } header: {
          Text("Window")
        } footer: {
          Text("How far back the forecast looks.")
        }

        Section {
          ForEach(TrendSmoothing.allCases) { smoothing in
            option(
              smoothing.title, smoothing.explanation, chosen: smoothing == model.trendSmoothing)
          }
        } header: {
          Text("Trend smoothing")
        } footer: {
          Text("Only changes dates when milestones count by trend weight.")
        }

        Section("The range under a date") {
          Text(
            "How sure the forecast is. It's the dates at a pace a little faster and a little slower than your fitted one, by how much your weigh-ins bounce around it: about two chances in three of landing in between. Steady weigh-ins narrow it."
          )
        }

        Section("When there's no date") {
          Text("Not enough weigh-ins: the forecast needs at least 3 over a week.")
          Text("Trending away: your recent weigh-ins are moving away from your goal.")
          Text("Curve levels off: with Curve, your easing pace bottoms out before this weight.")
          Text("Over 3 years: at this pace it's more than 3 years away.")
        }
      }
      .navigationTitle("Milestone dates")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }

  private func option(_ title: String, _ explanation: String, chosen: Bool) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
        .foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
        .accessibilityLabel("Chosen")
        .accessibilityHidden(!chosen)
      ChoiceRow(title: title, explanation: explanation)
    }
  }
}
