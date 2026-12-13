// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct MilestonesView: View {
  @Environment(AppModel.self) private var model
  @State private var showingHelp = false
  @State private var sharing: Milestone?

  var body: some View {
    NavigationStack {
      List {
        if model.activePregnancy != nil {
          Section {
            GoalPausedNote()
          }
        }
        if let goal = model.goal {
          Section {
            ForEach(model.analysis.milestones) { milestone in
              MilestoneRow(
                goal: goal, milestone: milestone, unit: model.unit,
                noDateReason: noDateReason(goal: goal)
              )
              .contentShape(Rectangle())
              .onTapGesture { if milestone.isReached { sharing = milestone } }
              .accessibilityAction(named: "Share") {
                if milestone.isReached { sharing = milestone }
              }
            }
          } footer: {
            Text(footer)
          }
        }
      }
      .navigationTitle("Milestones")
      .toolbar {
        Button("How dates work", systemImage: "info.circle") { showingHelp = true }
      }
      .sheet(isPresented: $showingHelp) { MilestoneDatesHelp() }
      .sheet(item: $sharing) { milestone in
        if let goal = model.goal {
          CelebrationView(goal: goal, milestone: milestone, unit: model.unit, celebrate: false)
        }
      }
    }
  }

  private var footer: String {
    let counting =
      model.progressBasis == .scale
      ? "A milestone counts as reached the first time a weigh-in gets to it."
      : "A milestone counts as reached when your trend weight crosses it, so one light weigh-in won't trigger it early."
    let fallback =
      model.analysis.curveFellBack
      ? " Your curve levels off before your goal, so these dates use Slowing pace." : ""
    return
      "\(counting) Forecasts use your weigh-ins \(model.forecastWindowPhrase).\(fallback) The range under a date is where it will likely fall. Tap a reached milestone to share it. Tap ⓘ for how dates are worked out."
  }

  /// Why an unreached milestone has no date, in a few words.
  private func noDateReason(goal: Goal) -> String {
    let analysis = model.analysis
    guard let projection = analysis.projection else { return "Needs more weigh-ins" }
    if analysis.isTrendingAway(from: goal) { return "Trending away" }
    if case .quadratic = projection.shape { return "Curve levels off first" }
    return "Over 3 years away"
  }
}

private struct MilestoneRow: View {
  let goal: Goal
  let milestone: Milestone
  let unit: WeightUnit
  let noDateReason: String

  var body: some View {
    HStack(spacing: 12) {
      Image(
        systemName: milestone.isReached
          ? "checkmark.circle.fill" : (milestone.kind == .goal ? "flag.checkered" : "circle")
      )
      .font(.title2)
      .foregroundStyle(milestone.isReached ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))

      VStack(alignment: .leading, spacing: 2) {
        Text(milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit)).font(
          .headline)
        Text(unit.format(milestone.targetKilograms)).foregroundStyle(.secondary)
        Text(goal.bodyWeightChangeText(at: milestone.targetKilograms))
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      Spacer()

      VStack(alignment: .trailing, spacing: 2) {
        if let reached = milestone.reachedOn {
          Text("Reached").font(.caption).foregroundStyle(.secondary)
          Text(reached, format: .dateTime.month(.abbreviated).day().year())
        } else if let projected = milestone.projectedOn {
          Text("Projected").font(.caption).foregroundStyle(.secondary)
          Text(projected, format: .dateTime.month(.abbreviated).day().year())
          if let range = milestone.projectedRange {
            Text(
              "\(range.lowerBound.formatted(.dateTime.month(.abbreviated).day())) – \(range.upperBound.formatted(.dateTime.month(.abbreviated).day()))"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          } else {
            Text(projected.relativeFromNow).font(.caption).foregroundStyle(.secondary)
          }
        } else {
          Text("No date").font(.caption).foregroundStyle(.secondary)
          Text(noDateReason).font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    .padding(.vertical, 4)
  }
}
