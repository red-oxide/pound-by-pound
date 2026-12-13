// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

extension Pregnancy.Status {
  var title: String {
    switch self {
    case .below: "Below the recommended range"
    case .within: "Within the recommended range"
    case .above: "Above the recommended range"
    }
  }

  var color: Color {
    switch self {
    case .within: .green
    case .below, .above: .orange
    }
  }
}

/// Today during a pregnancy: the week, the gain so far, and how it compares with the
/// recommended gain by now.
struct PregnancyCard: View {
  @Environment(AppModel.self) private var model
  @State private var showingAbout = false
  let pregnancy: Pregnancy
  let current: Double

  var body: some View {
    let unit = model.unit
    let now = Date.now
    let gain = pregnancy.gain(at: current)
    Card {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Week \(pregnancy.weekNumber(at: now)) · trimester \(pregnancy.trimester(at: now))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          Text(unit.formatDelta(gain))
            .font(.system(.largeTitle, design: .rounded).weight(.bold))
          Text("since before pregnancy (\(unit.format(pregnancy.prePregnancyKilograms)))")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 2) {
          Text("Due").font(.subheadline).foregroundStyle(.secondary)
          Text(pregnancy.dueDate, format: .dateTime.month(.abbreviated).day())
            .font(.title3.weight(.semibold))
        }
      }

      if let range = pregnancy.recommendedGain(at: now),
        let status = pregnancy.status(kilograms: current, at: now)
      {
        Divider()
        LabeledContent("Recommended by now") {
          Text("\(unit.number(range.lowerBound)) to \(unit.format(range.upperBound))")
        }
        if let total = pregnancy.recommendedTotal {
          LabeledContent("By full term") {
            Text("\(unit.number(total.lowerBound)) to \(unit.format(total.upperBound))")
          }
        }
        Label(status.title, systemImage: status == .within ? "checkmark.circle" : "info.circle")
          .foregroundStyle(status.color)
          .font(.subheadline)
      } else {
        Text(
          pregnancy.heightSquared == nil
            ? "Add your height to see the recommended range."
            : "There's no published range for this case; your midwife or doctor can advise."
        )
        .font(.footnote)
        .foregroundStyle(.secondary)
      }

      Button("About these ranges", systemImage: "info.circle") { showingAbout = true }
        .font(.footnote)
    }
    .sheet(isPresented: $showingAbout) { PregnancyRangesInfo(pregnancy: pregnancy) }
  }
}

/// Where the ranges come from, and that a midwife or doctor's advice comes first.
struct PregnancyRangesInfo: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(AppModel.self) private var model
  let pregnancy: Pregnancy

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text(
            "The ranges follow the \(GestationalWeightGain.source). They're based on your BMI before pregnancy\(pregnancy.prePregnancyBMI.map { " (\($0.formatted(.number.precision(.fractionLength(1)))), \(BMICategory(bmi: $0).title.lowercased()))" } ?? ""). About 0.5 to 2 kg (1 to 4.4 lb) is expected in the first trimester, then a steady gain through to 40 weeks."
          )
          Text(
            "Every pregnancy is different. Your midwife or doctor may recommend something else for you: follow their advice. This app only shows your own weigh-ins against the published ranges; it isn't medical advice."
          )
          .foregroundStyle(.secondary)
        }
        Section("Recommended total by full term") {
          ForEach([BMICategory.underweight, .healthy, .overweight, .obesity1], id: \.self) {
            category in
            let total = GestationalWeightGain.total(for: category, twins: pregnancy.twins)
            LabeledContent(category == .obesity1 ? "Obesity (BMI 30 and over)" : category.title) {
              Text(
                total.map {
                  "\(model.unit.number($0.lowerBound)) to \(model.unit.format($0.upperBound))"
                } ?? "No published range")
            }
            .fontWeight(category == pregnancy.category.map(Self.group) ? .semibold : .regular)
          }
        }
        Section {
          Text(
            "Many smart scales advise turning off body composition (bioimpedance) during pregnancy. Check your scale's guidance; weight on its own is fine."
          )
          .font(.footnote)
          .foregroundStyle(.secondary)
        }
      }
      .navigationTitle("Pregnancy weight gain")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
  }

  /// The guidelines group all obesity classes together.
  private static func group(_ category: BMICategory) -> BMICategory {
    switch category {
    case .obesity2, .obesity3: .obesity1
    default: category
    }
  }
}

/// Shown on Today when a goal is waiting for the pregnancy to end.
struct GoalPausedNote: View {
  var body: some View {
    Label {
      Text(
        "Your goal, milestones and forecasts are paused during your pregnancy. They pick up again when you mark it as ended in Settings."
      )
    } icon: {
      Image(systemName: "pause.circle")
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Start, edit, end or record a pregnancy.
struct PregnancyEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  private let existing: Pregnancy?

  @State private var dueDate: Date
  @State private var ended: Bool
  @State private var endDate: Date
  @State private var preWeight: Double?
  /// In centimetres or inches, whichever goes with the weight unit; only asked for when
  /// the scale doesn't report BMI.
  @State private var height: Double?
  @State private var twins: Bool
  @State private var confirmingDelete = false
  /// The weight last filled in from Health, so a new due date can update it until
  /// it's typed over.
  @State private var suggested: Double?

  init(existing: Pregnancy?, unit: WeightUnit, suggestedPreKilograms: Double?) {
    self.existing = existing
    let due = existing?.dueDate ?? Calendar.current.date(byAdding: .month, value: 6, to: .now)!
    _dueDate = State(initialValue: due)
    _ended = State(initialValue: existing?.endDate != nil)
    _endDate = State(initialValue: existing?.endDate ?? .now)
    _preWeight = State(
      initialValue: (existing?.prePregnancyKilograms ?? suggestedPreKilograms).map {
        (unit.fromKilograms($0) * 10).rounded() / 10
      })
    _height = State(
      initialValue: existing?.heightSquared.map {
        let metres = $0.squareRoot()
        return unit == .pounds ? (metres / 0.0254).rounded() : (metres * 100).rounded()
      })
    _twins = State(initialValue: existing?.twins ?? false)
  }

  private var unit: WeightUnit { model.unit }
  private var heightUnit: String { unit == .pounds ? "in" : "cm" }

  /// From the scale's BMI when it has one, otherwise from the height entered.
  private var heightSquared: Double? {
    if let height, height > 0 {
      let metres = unit == .pounds ? height * 0.0254 : height / 100
      return metres * metres
    }
    return existing?.heightSquared ?? model.heightSquared
  }

  var body: some View {
    Form {
      Section {
        DatePicker("Due date", selection: $dueDate, displayedComponents: .date)
        Toggle("Twins", isOn: $twins)
      } footer: {
        let week = Pregnancy(dueDate: dueDate, prePregnancyKilograms: 1, heightSquared: nil)
          .weekNumber(at: ended ? endDate : .now)
        Text(ended ? "Ended at week \(week)." : "That's week \(week) today.")
      }

      Section {
        LabeledContent("Weight before") {
          HStack {
            TextField(
              unit.symbol, value: $preWeight, format: .number.precision(.fractionLength(0...1))
            )
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            Text(unit.symbol).foregroundStyle(.secondary)
          }
        }
        if model.heightSquared == nil || height != nil {
          LabeledContent("Height") {
            HStack {
              TextField(heightUnit, value: $height, format: .number.precision(.fractionLength(0)))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
              Text(heightUnit).foregroundStyle(.secondary)
            }
          }
        }
      } header: {
        Text("Before pregnancy")
      } footer: {
        Text(
          model.heightSquared == nil
            ? "Your weight and height before pregnancy set the recommended range. Filled in from your last weigh-in before it began, if there is one."
            : "Your weight before pregnancy sets the recommended range, with your height from your scale's BMI. Filled in from your last weigh-in before it began, if there is one."
        )
      }

      Section {
        Toggle("Pregnancy has ended", isOn: $ended)
        if ended {
          DatePicker("Ended on", selection: $endDate, in: ...Date.now, displayedComponents: .date)
        }
      } footer: {
        Text(
          "When it ends, your goal and milestones pick up again, and this pregnancy is kept so weigh-ins from it are marked as pregnancy weight."
        )
      }

      if existing != nil {
        Section {
          Button("Delete pregnancy", role: .destructive) { confirmingDelete = true }
        }
      }
    }
    .navigationTitle(existing == nil ? "Pregnancy" : "Edit pregnancy")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("Save", action: save).disabled((preWeight ?? 0) <= 0)
      }
    }
    .onAppear { suggestWeight() }
    .onChange(of: dueDate) { suggestWeight() }
    .confirmationDialog(
      "Delete this pregnancy?", isPresented: $confirmingDelete, titleVisibility: .visible
    ) {
      Button("Delete", role: .destructive) {
        if let existing { model.deletePregnancy(existing) }
        dismiss()
      }
    } message: {
      Text("Your weigh-ins stay in Apple Health; they just won't be marked as pregnancy weight.")
    }
  }

  /// Fills in the last weigh-in before the pregnancy began, for a new pregnancy whose
  /// weight hasn't been typed in.
  private func suggestWeight() {
    guard existing == nil, preWeight == nil || preWeight == suggested,
      let kilograms = model.suggestedPrePregnancyKilograms(dueDate: dueDate)
    else { return }
    let value = (unit.fromKilograms(kilograms) * 10).rounded() / 10
    suggested = value
    preWeight = value
  }

  private func save() {
    guard let preWeight else { return }
    var pregnancy =
      existing
      ?? Pregnancy(
        dueDate: dueDate, prePregnancyKilograms: unit.toKilograms(preWeight),
        heightSquared: heightSquared, twins: twins)
    pregnancy.dueDate = Calendar.current.startOfDay(for: dueDate)
    pregnancy.endDate = ended ? Calendar.current.startOfDay(for: endDate) : nil
    pregnancy.prePregnancyKilograms = unit.toKilograms(preWeight)
    pregnancy.heightSquared = heightSquared
    pregnancy.twins = twins
    model.savePregnancy(pregnancy)
    dismiss()
  }
}

/// A pregnancy looked back on: how much was gained, against the recommended range.
struct PregnancyDetail: View {
  @Environment(AppModel.self) private var model
  let pregnancy: Pregnancy

  var body: some View {
    let unit = model.unit
    let end = pregnancy.expectedEnd
    let weighIns = model.samples.filter { pregnancy.contains($0.date) }
    let last = weighIns.last
    List {
      Section {
        LabeledContent(
          "Due", value: pregnancy.dueDate.formatted(date: .abbreviated, time: .omitted))
        if let ended = pregnancy.endDate {
          LabeledContent(
            "Ended",
            value:
              "\(ended.formatted(date: .abbreviated, time: .omitted)), week \(pregnancy.weekNumber(at: ended))"
          )
        }
        LabeledContent("Weight before", value: unit.format(pregnancy.prePregnancyKilograms))
        if let last {
          LabeledContent(
            "Highest", value: unit.format(weighIns.map(\.kilograms).max() ?? last.kilograms))
          LabeledContent(
            "Gain by the last weigh-in",
            value: unit.formatDelta(
              pregnancy.gain(at: last.kilograms)))
        }
        if let range = pregnancy.recommendedGain(at: end) {
          LabeledContent(
            "Recommended by then",
            value: "\(unit.number(range.lowerBound)) to \(unit.format(range.upperBound))")
        }
        LabeledContent("Weigh-ins", value: "\(weighIns.count)")
      }
      if !weighIns.isEmpty {
        Section("By week") {
          ForEach(weeklyGains(weighIns), id: \.week) { row in
            HStack {
              Text("Week \(row.week)")
              Spacer()
              Text(unit.formatDelta(pregnancy.gain(at: row.kilograms)))
              if let status = pregnancy.status(kilograms: row.kilograms, at: row.date) {
                Image(systemName: status == .within ? "checkmark.circle" : "circle.dashed")
                  .foregroundStyle(status.color)
                  .accessibilityLabel(status.title)
              }
            }
          }
        }
      }
      Section {
        NavigationLink("Edit") {
          PregnancyEditor(existing: pregnancy, unit: unit, suggestedPreKilograms: nil)
        }
      }
    }
    .navigationTitle(
      "Pregnancy, due \(pregnancy.dueDate.formatted(.dateTime.month(.abbreviated).year()))"
    )
    .navigationBarTitleDisplayMode(.inline)
  }

  /// The last weigh-in of each pregnancy week.
  private func weeklyGains(_ samples: [WeightSample]) -> [(
    week: Int, kilograms: Double, date: Date
  )] {
    var byWeek: [Int: WeightSample] = [:]
    for sample in samples { byWeek[pregnancy.weekNumber(at: sample.date)] = sample }
    return byWeek.keys.sorted().map {
      (week: $0, kilograms: byWeek[$0]!.kilograms, date: byWeek[$0]!.date)
    }
  }
}

/// Settings: start a pregnancy, see the one going on, and look back at past ones.
struct PregnancySection: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let ended = model.pregnancies.filter { !$0.isActive }
    Section {
      if let active = model.activePregnancy {
        NavigationLink {
          PregnancyEditor(existing: active, unit: model.unit, suggestedPreKilograms: nil)
        } label: {
          LabeledContent(
            "Pregnancy",
            value:
              "Week \(active.weekNumber(at: .now)) · due \(active.dueDate.formatted(.dateTime.month(.abbreviated).day()))"
          )
        }
      } else {
        NavigationLink("Track a pregnancy") {
          PregnancyEditor(existing: nil, unit: model.unit, suggestedPreKilograms: nil)
        }
      }
      ForEach(ended) { pregnancy in
        NavigationLink {
          PregnancyDetail(pregnancy: pregnancy)
        } label: {
          LabeledContent(
            "Past pregnancy",
            value: "Due \(pregnancy.dueDate.formatted(.dateTime.month(.abbreviated).year()))")
        }
      }
    } header: {
      Text("Pregnancy")
    } footer: {
      Text(
        "Tracks weight gain against the recommended range for each stage instead of your goal, and marks those weigh-ins as pregnancy weight when you look back. You can also add a past pregnancy."
      )
    }
  }
}
