// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct MilestonesView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    NavigationStack {
      List {
        if let goal = model.goal {
          Section {
            ForEach(model.analysis.milestones) { milestone in
              MilestoneRow(goal: goal, milestone: milestone, unit: model.unit)
            }
          } footer: {
            Text(
              model.progressBasis == .scale
                ? "A milestone counts as reached the first time a weigh-in gets to it. Forecasts use your weigh-ins \(model.forecastWindowPhrase). The range under a date is where it will likely fall. You can go by trend weight instead in Settings."
                : "A milestone counts as reached when your trend weight crosses it, so one light weigh-in won't trigger it early. Forecasts use your weigh-ins \(model.forecastWindowPhrase). The range under a date is where it will likely fall. You can go by the scale reading instead in Settings."
            )
          }
        }
      }
      .navigationTitle("Milestones")
    }
  }
}

private struct MilestoneRow: View {
  let goal: Goal
  let milestone: Milestone
  let unit: WeightUnit

  var body: some View {
    HStack(spacing: 12) {
      Image(
        systemName: milestone.isReached
          ? "checkmark.circle.fill" : (milestone.kind == .goal ? "flag.checkered" : "circle")
      )
      .font(.title2)
      .foregroundStyle(milestone.isReached ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))

      VStack(alignment: .leading, spacing: 2) {
        Text(milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss)).font(.headline)
        Text(unit.format(milestone.targetKilograms)).foregroundStyle(.secondary)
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
          Text("No forecast").font(.caption).foregroundStyle(.secondary)
        }
      }
    }
    .padding(.vertical, 4)
  }
}
