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
    case .scale: "Scale weight"
    }
  }

  var explanation: String {
    switch self {
    case .trend:
      "Goes by your trend weight, an average of recent weigh-ins. A milestone counts once you're really there, not after one light morning. Dates come about a week later."
    case .scale:
      "Goes by what the scale says. A milestone counts the first morning the scale shows it, even if the next day is higher. Dates come sooner."
    }
  }

  static let intro =
    "Which weight decides your progress and when a milestone is reached. Your scale bounces a pound or two from day to day with water and food; trend weight evens that out."
}

extension ForecastModel {
  var title: String {
    switch self {
    case .line: "Steady pace"
    case .weightedLine: "Recent pace"
    case .slowing: "Slowing pace"
    case .curve: "Follow the curve"
    }
  }

  var explanation: String {
    switch self {
    case .line:
      "Assumes you keep losing what you've averaged lately, every week. Lost 1.5 lb a week? It counts on 1.5 lb every week until the goal."
    case .weightedLine:
      "Like Steady pace, but your last week or two count the most. Shows quickly whether a change is working; one slow week can push every date out."
    case .slowing:
      "Assumes you lose a little less each week as you get lighter, which is what happens for most people. Gives later, more realistic dates near the goal."
    case .curve:
      "Follows whether your pace has been speeding up or slowing down, and assumes that keeps going. If that levels off before your goal, the dates use Slowing pace instead."
    }
  }

  static let intro =
    "How the app guesses your future pace from your past weigh-ins. Each choice shows the goal date it gives you right now."
}

extension TrendSmoothing {
  var title: String {
    switch self {
    case .light: "Quick"
    case .medium: "Balanced"
    case .heavy: "Steady"
    case .sevenDay: "7-day average"
    }
  }

  var explanation: String {
    switch self {
    case .light:
      "Moves a lot with each weigh-in: close to the scale, but jumpier."
    case .medium:
      "Follows real change within a week or two, without jumping at every weigh-in. Best for most people who weigh in daily."
    case .heavy:
      "Barely moves from day to day; takes a few weeks to show a change."
    case .sevenDay:
      "The plain average of your last 7 days of weigh-ins. Easy to check yourself."
    }
  }

  static let intro =
    "How quickly trend weight follows the scale. Quicker shows changes sooner but wobbles more; steadier is calmer but slower to show real change."
}

/// The forecast windows offered in Settings.
struct ForecastWindow: Identifiable {
  let days: Int
  let title: String
  let explanation: String
  var id: Int { days }

  static let intro =
    "How many past weigh-ins the forecast learns your pace from. Fewer react faster to a change; more are steadier."

  static let all = [
    ForecastWindow(
      days: 14, title: "Last 2 weeks",
      explanation: "Only the last 2 weeks: reacts fastest, but one odd week moves every date."),
    ForecastWindow(
      days: 28, title: "Last 4 weeks", explanation: "Quick to catch a change in your habits."),
    ForecastWindow(
      days: 56, title: "Last 8 weeks",
      explanation: "A good balance: one bad week barely moves the dates."),
    ForecastWindow(
      days: 90, title: "Last 12 weeks", explanation: "Very steady; slow to notice a new pace."),
    ForecastWindow(
      days: 182, title: "Last 6 months", explanation: "Your long-run pace."),
    ForecastWindow(
      days: 365, title: "Last year", explanation: "Your pace over the past year."),
    ForecastWindow(
      days: WeightAnalysis.sinceStartWindow, title: "Since start",
      explanation: "Everything since you set this goal: your average pace so far."),
  ]
}

/// A picker row: the choice's name with what it means beneath.
struct ChoiceRow: View {
  let title: String
  let explanation: String
  /// What this choice would do with your data, e.g. "Goal: Apr 6, 2027".
  var detail: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
      if let detail, !detail.isEmpty {
        Text(detail).font(.subheadline.weight(.semibold)).foregroundStyle(.tint)
      }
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
    /// Worked out only when the list opens, e.g. the goal date this choice gives.
    var detail: (() -> String)? = nil
  }

  let title: String
  /// What this setting is for, in a sentence or two, above the choices.
  var intro: String? = nil
  @Binding var selection: Value
  let options: [Option]

  var body: some View {
    NavigationLink {
      List {
        Section {
          ForEach(options.indices, id: \.self) { index in
            row(options[index])
          }
        } header: {
          if let intro {
            Text(intro).textCase(nil).font(.subheadline).foregroundStyle(.secondary)
              .padding(.bottom, 6)
          }
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
    } label: {
      LabeledContent(title, value: options.first { $0.value == selection }?.title ?? "")
    }
  }

  private func row(_ option: Option) -> some View {
    Button {
      selection = option.value
    } label: {
      HStack {
        ChoiceRow(
          title: option.title, explanation: option.explanation, detail: option.detail?())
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
          Text("Track progress by")
        }

        Section {
          ForEach(ForecastModel.allCases) { shape in
            option(shape.title, shape.explanation, chosen: shape == model.forecastModel)
          }
        } header: {
          Text("Future pace")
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
          Text("Learn pace from")
        } footer: {
          Text(ForecastWindow.intro)
        }

        Section {
          ForEach(TrendSmoothing.allCases) { smoothing in
            option(
              smoothing.title, smoothing.explanation, chosen: smoothing == model.trendSmoothing)
          }
        } header: {
          Text("Follows the scale")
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
          Text(
            "Curve levels off: with Follow the curve, if your pace levels off before the goal, dates use Slowing pace instead, so this only shows when that can't reach it either."
          )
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
