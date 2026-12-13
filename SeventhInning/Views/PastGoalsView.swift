// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

/// Goals you've finished or replaced.
struct PastGoalsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    List {
      ForEach(model.pastGoals) { record in
        NavigationLink {
          PastGoalDetail(record: record)
        } label: {
          PastGoalRow(record: record, unit: model.unit)
        }
      }
      .onDelete { model.deletePastGoals(at: $0) }
    }
    .navigationTitle("Past goals")
    .overlay {
      if model.pastGoals.isEmpty {
        ContentUnavailableView("No past goals", systemImage: "flag.checkered")
      }
    }
  }
}

private struct PastGoalRow: View {
  let record: GoalRecord
  let unit: WeightUnit

  var body: some View {
    HStack {
      Image(systemName: record.reached ? "checkmark.seal.fill" : "flag")
        .foregroundStyle(record.reached ? .green : .secondary)
        .font(.title3)
        .accessibilityLabel(record.reached ? "Reached" : "Ended")
      VStack(alignment: .leading, spacing: 2) {
        Text(
          "\(unit.format(record.goal.startKilograms)) → \(unit.format(record.goal.targetKilograms))"
        )
        .font(.headline)
        Text(
          "\(record.goal.startDate.formatted(.dateTime.month(.abbreviated).day().year())) – \(record.endedOn.formatted(.dateTime.month(.abbreviated).day().year()))"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      Spacer()
      if let end = record.endKilograms {
        Text(record.goal.bodyWeightChangeText(at: end))
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
}

private struct PastGoalDetail: View {
  @Environment(AppModel.self) private var model
  let record: GoalRecord

  var body: some View {
    let unit = model.unit
    let goal = record.goal
    List {
      Section {
        LabeledContent("Result", value: record.reached ? "Goal reached" : "Ended early")
        LabeledContent(
          "Start",
          value:
            "\(unit.format(goal.startKilograms)) on \(goal.startDate.formatted(date: .abbreviated, time: .omitted))"
        )
        LabeledContent("Goal", value: unit.format(goal.targetKilograms))
        if let end = record.endKilograms, let change = record.changeKilograms {
          LabeledContent("Ended at", value: unit.format(end))
          LabeledContent("Change", value: unit.formatDelta(change))
          LabeledContent("Body weight", value: goal.bodyWeightChangeText(at: end))
        }
        LabeledContent(
          record.reached ? "Took" : "Lasted",
          value: "\(record.days) day\(record.days == 1 ? "" : "s")")
      }
      Section("Milestones") {
        ForEach(Array(record.milestones.enumerated()), id: \.offset) { _, milestone in
          HStack {
            Image(systemName: milestone.reachedOn == nil ? "circle" : "checkmark.circle.fill")
              .foregroundStyle(milestone.reachedOn == nil ? .secondary : Color.green)
              .accessibilityHidden(true)
            VStack(alignment: .leading) {
              Text(milestone.title)
              Text(
                "\(unit.format(milestone.kilograms)) · \(goal.bodyWeightChangeText(at: milestone.kilograms))"
              )
              .font(.caption)
              .foregroundStyle(.secondary)
            }
            Spacer()
            if let reached = milestone.reachedOn {
              Text(reached, format: .dateTime.month(.abbreviated).day().year())
                .font(.subheadline)
            } else {
              Text("Not reached").font(.subheadline).foregroundStyle(.secondary)
            }
          }
        }
      }
    }
    .navigationTitle("\(unit.format(goal.startKilograms)) → \(unit.format(goal.targetKilograms))")
    .navigationBarTitleDisplayMode(.inline)
  }
}
