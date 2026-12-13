// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct GoalEditorView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  private let existing: Goal?
  private let unit: WeightUnit

  // Weights are edited in the display unit.
  @State private var startDate: Date
  @State private var startWeight: Double?
  @State private var targetWeight: Double?
  @State private var hasTargetDate: Bool
  @State private var targetDate: Date
  @State private var mode: MilestoneMode
  @State private var percentsText: String
  /// The step for "every set amount" milestones, in the display unit.
  @State private var step: Double?
  /// Set for a bulk, gaining at a recommended pace to build muscle.
  @State private var bulk: BulkExperience?

  init(existing: Goal?, unit: WeightUnit, suggestedStartKilograms: Double?) {
    self.existing = existing
    self.unit = unit
    _startDate = State(initialValue: existing?.startDate ?? .now)
    _startWeight = State(
      initialValue: (existing?.startKilograms ?? suggestedStartKilograms).map {
        Self.round(unit.fromKilograms($0))
      })
    _targetWeight = State(
      initialValue: existing.map { Self.round(unit.fromKilograms($0.targetKilograms)) })
    _hasTargetDate = State(initialValue: existing?.targetDate != nil)
    _targetDate = State(
      initialValue: existing?.targetDate ?? Calendar.current.date(
        byAdding: .month, value: 6, to: .now)!)
    let mode = existing?.milestoneMode ?? .progressToGoal
    _mode = State(initialValue: mode)
    _percentsText = State(
      initialValue: Self.text(for: existing?.milestonePercents ?? mode.defaultPercents))
    _bulk = State(initialValue: existing?.bulk)
    _step = State(
      initialValue: Self.round(
        unit.fromKilograms(existing?.milestoneStepKilograms ?? Self.defaultStep(for: unit))))
  }

  var body: some View {
    Form {
      Section("Start") {
        DatePicker("Start date", selection: $startDate, in: ...Date.now, displayedComponents: .date)
        weightField("Starting weight", value: $startWeight)
        if let fromHealth = model.weight(onOrAfter: startDate) {
          Button("Use \(unit.format(fromHealth)) from Health") {
            startWeight = Self.round(unit.fromKilograms(fromHealth))
          }
        }
      }

      Section {
        Picker("Type", selection: $bulk) {
          Text("Lose or gain weight").tag(BulkExperience?.none)
          Text("Bulk (build muscle)").tag(BulkExperience?.some(.newer))
        }
        .onChange(of: bulk) { old, new in
          // Keep the experience when switching between the two bulk paces.
          if old != nil, new == .newer, old == .experienced { bulk = .experienced }
        }
        if bulk != nil {
          Picker("Training", selection: $bulk) {
            ForEach(BulkExperience.allCases) { experience in
              Text(experience.title).tag(BulkExperience?.some(experience))
            }
          }
        }
      } header: {
        Text("Goal type")
      } footer: {
        if let bulk {
          Text(
            "Aims for \(bulk.weeklyPercent.lowerBound.formatted())–\(bulk.weeklyPercent.upperBound.formatted())% of body weight a week, so more of the gain is muscle (\(BulkExperience.source)). Today shows your pace and how your gain splits between lean mass and fat."
          )
        }
      }

      Section("Goal") {
        weightField("Goal weight", value: $targetWeight)
        Toggle("Target date", isOn: $hasTargetDate)
        if hasTargetDate {
          DatePicker(
            "Reach goal by", selection: $targetDate, in: Date.now..., displayedComponents: .date)
        }
      }

      if !checks.isEmpty {
        Section {
          ForEach(checks.indices, id: \.self) { index in
            Label(message(for: checks[index]), systemImage: "exclamationmark.triangle")
              .foregroundStyle(.orange)
          }
        } footer: {
          Text("You can still save this goal. These are only suggestions, not medical advice.")
        }
      }

      Section {
        Picker("Milestones", selection: $mode) {
          Text("% of the way to goal").tag(MilestoneMode.progressToGoal)
          Text("% of body weight").tag(MilestoneMode.bodyWeight)
          Text("Every set amount").tag(MilestoneMode.amount)
        }
        .onChange(of: mode) { _, newMode in
          percentsText = Self.text(for: newMode.defaultPercents)
        }
        if mode == .amount {
          weightField("Every", value: $step)
        } else {
          TextField("Percentages", text: $percentsText)
            .keyboardType(.numbersAndPunctuation)
        }
      } header: {
        Text("Milestones")
      } footer: {
        Text(milestoneFooter)
      }
    }
    .navigationTitle(existing == nil ? "Set goal" : "Edit goal")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save", action: save).disabled(!isValid)
      }
    }
  }

  private func weightField(_ title: String, value: Binding<Double?>) -> some View {
    LabeledContent(title) {
      HStack {
        TextField(unit.symbol, value: value, format: .number.precision(.fractionLength(0...1)))
          .keyboardType(.decimalPad)
          .multilineTextAlignment(.trailing)
        Text(unit.symbol).foregroundStyle(.secondary)
      }
    }
  }

  /// Warnings about the goal as entered so far: a fast pace or a very low goal weight.
  private var checks: [GoalCheck] {
    guard let startWeight, let targetWeight, startWeight > 0, targetWeight > 0 else { return [] }
    let draft = Goal(
      startDate: Calendar.current.startOfDay(for: startDate),
      startKilograms: unit.toKilograms(startWeight),
      targetKilograms: unit.toKilograms(targetWeight),
      targetDate: hasTargetDate ? targetDate : nil, bulk: bulk)
    return GoalCheck.checks(for: draft, heightSquared: model.heightSquared)
  }

  private func message(for check: GoalCheck) -> String {
    switch check {
    case .fastPace(let pace, let limit):
      "Reaching this by \(targetDate.formatted(date: .abbreviated, time: .omitted)) means losing about \(unit.format(pace)) a week. Health guidance usually suggests no more than \(unit.format(limit)) a week, so a later date may be safer and easier to keep to."
    case .fastBulk(let percent, let limit):
      "Reaching this by \(targetDate.formatted(date: .abbreviated, time: .omitted)) means gaining about \(percent.formatted(.number.precision(.fractionLength(2))))% of your body weight a week, faster than the recommended \(limit.formatted())%. Faster gains tend to be more fat than muscle, so a later date may suit a bulk better."
    case .belowHealthyBMI(let bmi):
      "This goal is a BMI of \(bmi.formatted(.number.precision(.fractionLength(1)))), below the healthy range (\(BMICategory.healthy.rangeDescription)) for your height. Check with a doctor before aiming for it."
    }
  }

  private var parsedPercents: [Double] {
    percentsText
      .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "%" })
      .compactMap { Double($0) }
      .filter { $0 > 0 && $0 < 100 }
  }

  private var isValid: Bool {
    guard let startWeight, let targetWeight, startWeight > 0, targetWeight > 0 else { return false }
    if mode == .amount, (step ?? 0) <= 0 { return false }
    if bulk != nil { return targetWeight > startWeight }
    return startWeight != targetWeight
  }

  private var milestoneFooter: String {
    let example = parsedPercents.first.map { $0.formatted() } ?? "10"
    switch mode {
    case .progressToGoal:
      return
        "Comma-separated. \(example) means \(example)% of the way from your start to your goal. The goal itself is always the last milestone."
    case .bodyWeight:
      return
        "Comma-separated. \(example) means losing (or gaining) \(example)% of your starting weight. Milestones past your goal are skipped."
    case .amount:
      let amount = (step ?? 5).formatted(.number.precision(.fractionLength(0...1)))
      return
        "A milestone every \(amount) \(unit.symbol) lost (or gained) from your start, then the goal itself."
    }
  }

  private func save() {
    guard let startWeight, let targetWeight else { return }
    let goal = Goal(
      startDate: Calendar.current.startOfDay(for: startDate),
      startKilograms: unit.toKilograms(startWeight),
      targetKilograms: unit.toKilograms(targetWeight),
      targetDate: hasTargetDate ? targetDate : nil,
      milestoneMode: mode,
      milestonePercents: parsedPercents,
      milestoneStepKilograms: mode == .amount ? step.map { unit.toKilograms($0) } : nil,
      bulk: bulk
    )
    if existing == nil, model.goal != nil {
      // A new goal replaces the current one, which goes to Past goals.
      model.replaceGoal(with: goal)
    } else {
      model.updateGoal(goal)
    }
    dismiss()
  }

  private static func round(_ value: Double) -> Double { (value * 10).rounded() / 10 }

  /// 5 lb, or 2 kg for metric users.
  private static func defaultStep(for unit: WeightUnit) -> Double {
    unit == .pounds ? Goal.defaultStepKilograms : 2
  }

  private static func text(for percents: [Double]) -> String {
    percents.map { $0.formatted() }.joined(separator: ", ")
  }
}
