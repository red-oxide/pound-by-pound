// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct DashboardView: View {
  @Environment(AppModel.self) private var model
  @State private var showingAdd = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 16) {
          if model.isSampleMode {
            SampleDataBanner()
          }
          if let pregnancy = model.activePregnancy,
            let current = model.analysis.currentKilograms
          {
            if let days = model.daysSinceLastWeighIn {
              StaleDataNote(days: days)
            }
            PregnancyCard(pregnancy: pregnancy, current: current)
            Card("Trends") {
              WeightChart(goal: model.goal)
            }
            if model.goal != nil {
              GoalPausedNote()
            }
          } else if let goal = model.goal, let current = model.analysis.currentKilograms {
            if let days = model.daysSinceLastWeighIn {
              StaleDataNote(days: days)
            }
            CurrentCard(goal: goal, current: current)
            if goal.isBulk {
              BulkCard(goal: goal)
            }
            if let next = model.analysis.nextMilestone {
              NextMilestoneCard(goal: goal, milestone: next)
            }
            if let plateau = model.analysis.plateau(goal: goal) {
              PlateauCard(plateau: plateau)
            }
            ProjectionCard(goal: goal)
            CompositionCard(goal: goal)
            Card("Trends") {
              WeightChart(goal: goal)
            }
          } else {
            ContentUnavailableView {
              Label("No weigh-ins yet", systemImage: "scalemass")
            } description: {
              Text(
                model.healthConnected
                  ? "Weigh in on a smart scale that syncs to Apple Health, or add a weight by hand. If you have weighed in, check that this app can read Weight: Health app → your profile → Apps → Pound by Pound."
                  : "Connect Apple Health to read your weigh-ins, or add a weight by hand."
              )
            } actions: {
              if !model.healthConnected {
                Button("Connect Apple Health") { Task { await model.connectHealth() } }
                  .buttonStyle(.borderedProminent)
              }
              Button("Add weight") { showingAdd = true }
            }
          }
        }
        .padding()
      }
      .navigationTitle("Pound by Pound")
      .refreshable { await model.refresh() }
      .toolbar {
        Button("Add weight", systemImage: "plus") { showingAdd = true }
          .disabled(model.isSampleMode)
      }
      .sheet(isPresented: $showingAdd) { AddEntryView() }
    }
  }
}

/// Shown while trying the app with made-up weigh-ins.
private struct SampleDataBanner: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Card {
      Label("You're looking at sample data", systemImage: "sparkles")
        .font(.headline)
      Text(
        "These weigh-ins and this goal are made up. Nothing is read from or saved to Apple Health."
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      Button("Use my own data") { Task { await model.endSampleMode() } }
        .buttonStyle(.borderedProminent)
    }
  }
}

/// A bulk: the pace against the recommended range, and how the gain splits between
/// lean mass and fat.
private struct BulkCard: View {
  @Environment(AppModel.self) private var model
  let goal: Goal

  var body: some View {
    let unit = model.unit
    Card("Bulk") {
      if let pace = model.analysis.bulkPace(goal: goal) {
        LabeledContent("Pace (last 4 weeks)") {
          Text("\(pace.weeklyPercent.formatted(.number.precision(.fractionLength(2))))% / week")
        }
        LabeledContent("Recommended") {
          Text(
            "\(pace.recommended.lowerBound.formatted())–\(pace.recommended.upperBound.formatted())% · \(unit.format(goal.startKilograms * pace.recommended.lowerBound / 100))–\(unit.format(goal.startKilograms * pace.recommended.upperBound / 100))"
          )
        }
        switch pace.verdict {
        case .onPace:
          Label("On pace", systemImage: "checkmark.circle").foregroundStyle(.green)
        case .fast:
          Label(
            "Faster than recommended: more of the gain is likely fat.",
            systemImage: "hare"
          )
          .foregroundStyle(.orange)
        case .slow:
          Label("Slower than recommended.", systemImage: "tortoise")
            .foregroundStyle(.orange)
        }
      } else {
        Text("Your pace shows after four weeks of weigh-ins.")
          .foregroundStyle(.secondary)
      }
      if let change = CompositionChange.since(goal.startDate, in: model.samples),
        change.weightKilograms > 0
      {
        Divider()
        let leanShare = min(max(change.leanKilograms / change.weightKilograms, 0), 1)
        LabeledContent("Since \(change.from.formatted(.dateTime.month(.abbreviated).day()))") {
          Text(unit.formatDelta(change.weightKilograms))
        }
        LabeledContent("Lean · fat") {
          Text(
            "\(unit.formatDelta(change.leanKilograms)) · \(unit.formatDelta(change.fatKilograms))")
        }
        ProgressView(value: leanShare) {
          Text("\(Int((leanShare * 100).rounded()))% of the gain is lean mass")
            .font(.footnote)
        }
        .tint(.green)
        Text(
          "From your scale's body composition estimate, so watch the trend more than any one reading."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
  }
}

/// The trend has held steady for a few weeks: say so, kindly.
private struct PlateauCard: View {
  @Environment(AppModel.self) private var model
  let plateau: Plateau

  var body: some View {
    Card {
      Label("Holding steady", systemImage: "equal.circle")
        .font(.headline)
      Text(
        "Your trend has moved \(model.unit.format(abs(plateau.changeKilograms))) in \(plateau.days / 7) weeks. Plateaus are a normal part of changing weight: water, muscle and routines all shift. Keep weighing in; the forecast uses your longer-run pace, and the trend will show when things move again."
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
    }
  }
}

/// The last weigh-in is old, so trend and forecast lag behind.
private struct StaleDataNote: View {
  let days: Int

  var body: some View {
    Label {
      Text(
        "Your last weigh-in was \(days) days ago, so your trend and forecast may be out of date. Weigh in to update them."
      )
    } icon: {
      Image(systemName: "clock.badge.exclamationmark")
    }
    .font(.subheadline)
    .foregroundStyle(.orange)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
  }
}

private struct CurrentCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var showingTrendInfo = false
  /// The big number grows with the text size setting.
  @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 48.0
  let goal: Goal
  /// Where you are by the chosen basis (Settings → Track progress by): the
  /// latest weigh-in or the trend weight.
  let current: Double

  var body: some View {
    let unit = model.unit
    let byScale = model.progressBasis == .scale
    let progress = goal.progress(at: current)
    let remaining = goal.targetKilograms - current
    let latest = model.samples.last
    let trend = model.analysis.trendKilograms

    // Side by side normally; stacked at the largest text sizes.
    let layout =
      typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline))

    Card {
      layout {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 4) {
            if byScale {
              Text(
                latest.map { "Weigh-in · \($0.date.formatted(.relative(presentation: .named)))" }
                  ?? "Weigh-in")
            } else {
              Text("Trend weight")
              trendInfoButton(trend: current, latest: latest?.kilograms)
            }
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
          HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(unit.number(current))
              .font(.system(size: bigSize, weight: .bold, design: .rounded))
            Text(unit.symbol).font(.title3).foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(unit.format(current))
        }
        if !typeSize.isAccessibilitySize { Spacer() }
        VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
          Text("Since start").font(.subheadline).foregroundStyle(.secondary)
          Text(unit.formatDelta(current - goal.startKilograms))
            .font(.title3.weight(.semibold))
          Text(goal.bodyWeightChangeText(at: current))
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
      }

      HStack(spacing: 6) {
        if byScale {
          if let trend {
            Text("Trend \(unit.format(trend))")
            trendInfoButton(trend: trend, latest: latest?.kilograms)
          }
        } else if let latest {
          Text("Last weigh-in \(unit.format(latest.kilograms))")
        }
        if let fat = latest?.bodyFatPercent {
          Text("· \(fat.formatted(.number.precision(.fractionLength(1))))% fat")
        }
        if !byScale, let latest {
          Text("· \(latest.date.formatted(.relative(presentation: .named)))")
        }
      }
      .font(.footnote)
      .foregroundStyle(.secondary)

      ProgressView(value: min(max(progress, 0), 1)) {
        HStack {
          Text("\(Int((min(max(progress, 0), 1) * 100).rounded()))% of the way")
          Spacer()
          if goal.hasReached(goal.targetKilograms, at: current) {
            Text("Goal reached")
          } else {
            Text("\(unit.format(abs(remaining))) to go")
          }
        }
        .font(.subheadline)
      }
      .tint(.green)
    }
  }

  private func trendInfoButton(trend: Double, latest: Double?) -> some View {
    Button("About trend weight", systemImage: "info.circle") {
      showingTrendInfo = true
    }
    .labelStyle(.iconOnly)
    .popover(isPresented: $showingTrendInfo) {
      TrendInfo(
        unit: model.unit, trend: trend, latest: latest, basis: model.progressBasis,
        smoothing: model.trendSmoothing
      )
      .presentationCompactAdaptation(.popover)
    }
  }
}

/// What trend weight is, shown from the ⓘ next to it.
private struct TrendInfo: View {
  let unit: WeightUnit
  let trend: Double
  let latest: Double?
  let basis: ProgressBasis
  let smoothing: TrendSmoothing

  private var howItMoves: String {
    switch smoothing {
    case .light: "each new one moves the trend 20% of the way toward it"
    case .medium: "each new one moves the trend 10% of the way toward it"
    case .heavy: "each new one moves the trend 5% of the way toward it"
    case .sevenDay: "the trend is the average of your last 7 days"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Trend weight").font(.headline)
      Text(
        "Your weight evened out over recent weigh-ins. Day-to-day readings swing with water, salt and food; \(howItMoves), so a single heavy or light morning barely shifts it. You can change this in Settings."
      )
      Text(
        basis == .trend
          ? "Progress and milestones go by the trend, so one lucky weigh-in won't mark a milestone early. You can switch to the scale reading in Settings."
          : "Progress and milestones go by your scale reading; you can switch to the trend in Settings."
      )
      if let latest {
        Text(
          "Right now it's \(unit.format(trend)), and your last weigh-in was \(unit.format(latest))."
        )
        .foregroundStyle(.secondary)
      }
    }
    .font(.subheadline)
    .fixedSize(horizontal: false, vertical: true)
    .padding()
    .frame(width: 300)
  }
}

private struct NextMilestoneCard: View {
  @Environment(AppModel.self) private var model
  let goal: Goal
  let milestone: Milestone

  var body: some View {
    Card("Next milestone") {
      // One row normally; stacked when large text doesn't fit across.
      ViewThatFits(in: .horizontal) {
        HStack {
          name
          Spacer()
          when(alignment: .trailing)
        }
        VStack(alignment: .leading, spacing: 8) {
          name
          when(alignment: .leading)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  private var name: some View {
    HStack {
      Image(systemName: milestone.kind == .goal ? "flag.checkered" : "flag")
        .font(.title2)
        .foregroundStyle(.orange)
        .accessibilityHidden(true)
      VStack(alignment: .leading) {
        Text(milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: model.unit))
          .font(.headline)
        Text(
          "\(model.unit.format(milestone.targetKilograms)) · \(goal.bodyWeightChangeText(at: milestone.targetKilograms))"
        )
        .foregroundStyle(.secondary)
      }
    }
  }

  private func when(alignment: HorizontalAlignment) -> some View {
    VStack(alignment: alignment) {
      if let date = milestone.projectedOn {
        Text(date, format: .dateTime.month(.abbreviated).day())
          .font(.headline)
        Text(date.relativeFromNow).font(.caption).foregroundStyle(.secondary)
      } else {
        Text("No forecast yet").font(.subheadline).foregroundStyle(.secondary)
      }
    }
  }
}

private struct ProjectionCard: View {
  @Environment(AppModel.self) private var model
  let goal: Goal

  var body: some View {
    let analysis = model.analysis
    let unit = model.unit

    Card("Forecast") {
      if let projection = analysis.projection {
        LabeledContent("Pace (\(model.forecastWindowDescription))") {
          Text("\(unit.formatDelta(projection.kilogramsPerWeek)) / week")
        }

        if analysis.isTrendingAway(from: goal) {
          Label(
            "Your recent trend is moving away from your goal.",
            systemImage: "exclamationmark.triangle"
          )
          .foregroundStyle(.orange)
        } else if let goalDate = analysis.milestones.last?.projectedOn {
          LabeledContent("Goal on pace for") {
            Text(goalDate, format: .dateTime.month(.abbreviated).day().year())
          }
          LabeledContent("At goal") {
            Text(goal.bodyWeightChangeText(at: goal.targetKilograms))
          }
          if analysis.curveFellBack {
            Text(
              "Your curve levels off before your goal, so these dates use Slowing pace instead."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
          }
        } else if analysis.milestones.last?.isReached == true {
          Label("Goal reached", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
          NavigationLink("Set a new goal") {
            GoalEditorView(
              existing: nil, unit: unit, suggestedStartKilograms: model.latestKilograms)
          }
        } else {
          Text("At this pace the goal is more than 3 years out.").foregroundStyle(.secondary)
        }

        if let scale = BMIScale(samples: model.samples) {
          let crossings = analysis.bmiCrossings(goal: goal, scale: scale)
          if !crossings.isEmpty {
            Divider()
            Text("BMI categories ahead").font(.subheadline.weight(.semibold))
            ForEach(crossings) { crossing in
              BMICrossingRow(crossing: crossing, goal: goal, unit: unit)
            }
          }
        }

        if let schedule = analysis.schedule {
          Divider()
          LabeledContent("Target date") {
            Text(schedule.targetDate, format: .dateTime.month(.abbreviated).day().year())
          }
          LabeledContent("Pace needed") {
            Text("\(unit.formatDelta(schedule.requiredKilogramsPerWeek)) / week")
          }
          if let days = schedule.daysAhead {
            let whole = Int(abs(days).rounded())
            Label(
              days >= 0 ? "\(whole) days ahead of schedule" : "\(whole) days behind schedule",
              systemImage: days >= 0 ? "hare" : "tortoise"
            )
            .foregroundStyle(days >= 0 ? .green : .orange)
          }
        }
      } else {
        Text("Weigh in on at least 3 days across a week to see a forecast.")
          .foregroundStyle(.secondary)
      }
    }
  }
}

/// "Overweight → Healthy weight · Apr 6, 2027": when the forecast moves you into the
/// next BMI category.
private struct BMICrossingRow: View {
  let crossing: BMICrossing
  let goal: Goal
  let unit: WeightUnit

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      VStack(alignment: .leading, spacing: 2) {
        Text("\(crossing.from.title) → \(crossing.to.title)")
        Text(
          "\(goal.isLoss ? "Under" : "From") \(unit.format(crossing.kilograms)) · \(goal.bodyWeightChangeText(at: crossing.kilograms))"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      Spacer()
      if let date = crossing.projectedOn {
        VStack(alignment: .trailing, spacing: 2) {
          Text(date, format: .dateTime.month(.abbreviated).day().year())
          Text(date.relativeFromNow).font(.caption).foregroundStyle(.secondary)
        }
      } else {
        Text("No date yet").foregroundStyle(.secondary)
      }
    }
    .font(.subheadline)
    .accessibilityElement(children: .combine)
  }
}

/// Latest body fat, lean mass and BMI, and how the change since the goal's start splits
/// between fat and lean mass. Hidden when the scale only reports weight.
private struct CompositionCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var showingBMICategories = false
  let goal: Goal

  var body: some View {
    let unit = model.unit
    let latestFat = model.samples.last { $0.bodyFatPercent != nil }?.bodyFatPercent
    let latestLean = model.samples.last { $0.leanKilograms != nil }?.leanKilograms
    let latestBMI = model.samples.last { $0.bmi != nil }?.bmi
    let change = CompositionChange.since(goal.startDate, in: model.samples)

    if latestFat != nil || latestLean != nil || latestBMI != nil {
      Card("Body composition") {
        // Three across normally; a list at the largest text sizes.
        let statsLayout =
          typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
        statsLayout {
          if let latestFat {
            stat("Body fat", "\(latestFat.formatted(.number.precision(.fractionLength(1))))%")
          }
          if let latestLean {
            stat("Lean mass", unit.format(latestLean))
          }
          if let latestBMI {
            stat("BMI", latestBMI.formatted(.number.precision(.fractionLength(1))))
          }
        }
        if let latestBMI, let scale = BMIScale(samples: model.samples) {
          Divider()
          let category = BMICategory(bmi: latestBMI)
          HStack {
            Text(category.title).font(.subheadline.weight(.semibold))
            Spacer()
            Button("BMI categories", systemImage: "info.circle") { showingBMICategories = true }
              .labelStyle(.titleOnly)
              .font(.subheadline)
          }
          BMIBar(bmi: latestBMI)
          if let current = model.analysis.currentKilograms {
            let change = scale.changeToHealthy(from: current)
            Text(
              change == 0
                ? "In the healthy range for your height."
                : "\(unit.format(abs(change))) to \(change < 0 ? "lose" : "gain") to reach a healthy weight for your height (BMI \(BMICategory.healthy.rangeDescription))."
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
          }
        }
        if let change {
          Divider()
          LabeledContent("Since \(change.from.formatted(.dateTime.month(.abbreviated).day()))") {
            VStack(alignment: .trailing, spacing: 2) {
              Text("\(unit.formatDelta(change.fatKilograms)) fat")
              Text("\(unit.formatDelta(change.leanKilograms)) lean")
                .foregroundStyle(.secondary)
            }
          }
          .font(.subheadline)
        }
      }
      .sheet(isPresented: $showingBMICategories) { BMICategoriesView() }
    }
  }

  private func stat(_ title: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.caption).foregroundStyle(.secondary)
      Text(value).font(.title3.weight(.semibold))
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// BMI 15 to 45 as coloured category bands, with a marker where you are.
struct BMIBar: View {
  let bmi: Double
  private let range = 15.0...45.0

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      ZStack(alignment: .leading) {
        HStack(spacing: 1) {
          ForEach(BMICategory.allCases) { category in
            let low = max(category.lowerBound, range.lowerBound)
            let high = min(category.upperBound ?? range.upperBound, range.upperBound)
            Rectangle()
              .fill(category.color)
              .frame(
                width: max((high - low) / (range.upperBound - range.lowerBound) * width - 1, 0))
          }
        }
        .frame(height: 8)
        .clipShape(Capsule())

        Circle()
          .fill(.primary)
          .overlay(Circle().stroke(.background, lineWidth: 2))
          .frame(width: 14, height: 14)
          .offset(x: position(in: width) - 7)
      }
      .frame(height: 14)
    }
    .frame(height: 14)
    .accessibilityElement()
    .accessibilityLabel(
      "BMI \(bmi.formatted(.number.precision(.fractionLength(1)))), \(BMICategory(bmi: bmi).title)")
  }

  private func position(in width: Double) -> Double {
    let clamped = min(max(bmi, range.lowerBound), range.upperBound)
    return (clamped - range.lowerBound) / (range.upperBound - range.lowerBound) * width
  }
}

extension BMICategory {
  var color: Color {
    switch self {
    case .underweight: .blue
    case .healthy: .green
    case .overweight: .yellow
    case .obesity1: .orange
    case .obesity2: Color(red: 0.93, green: 0.35, blue: 0.2)
    case .obesity3: .red
    }
  }
}

/// Every BMI category with the weights it covers at your height, yours marked.
struct BMICategoriesView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let unit = model.unit
    let scale = BMIScale(samples: model.samples)
    let bmi = model.samples.last { $0.bmi != nil }?.bmi
    NavigationStack {
      List {
        if let bmi {
          Section {
            LabeledContent("Your BMI", value: bmi.formatted(.number.precision(.fractionLength(1))))
            BMIBar(bmi: bmi).padding(.vertical, 4)
          }
        }
        Section {
          ForEach(BMICategory.allCases) { category in
            HStack(alignment: .firstTextBaseline, spacing: 10) {
              Circle().fill(category.color).frame(width: 10, height: 10)
              VStack(alignment: .leading, spacing: 2) {
                Text(category.title).fontWeight(
                  bmi.map { BMICategory(bmi: $0) == category } == true ? .bold : .regular)
                Text("BMI \(category.rangeDescription)")
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
              Spacer()
              if let scale {
                Text(weights(category, scale: scale, unit: unit))
                  .font(.subheadline)
                  .foregroundStyle(.secondary)
              }
              if bmi.map({ BMICategory(bmi: $0) == category }) == true {
                Image(systemName: "checkmark").foregroundStyle(.tint)
                  .accessibilityLabel("You are here")
              }
            }
          }
        } header: {
          Text("Categories")
        } footer: {
          Text(
            "Weights are for your height, worked out from the BMI your scale reports. These are the adult categories used by the WHO and CDC. BMI is a rough guide: it can't tell muscle from fat, so muscular people can read high, and it isn't meant for children or pregnancy."
          )
        }
      }
      .navigationTitle("BMI")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }

  /// "Under 142 lb", "142–191 lb", "Over 268 lb".
  private func weights(_ category: BMICategory, scale: BMIScale, unit: WeightUnit) -> String {
    let range = scale.kilograms(for: category)
    let format = { (kg: Double) in
      unit.fromKilograms(kg).formatted(.number.precision(.fractionLength(0)))
    }
    switch (range.low, range.high) {
    case (nil, let high?): return "Under \(format(high)) \(unit.symbol)"
    case (let low?, nil): return "\(format(low)) \(unit.symbol) and over"
    case (let low?, let high?): return "\(format(low))–\(format(high)) \(unit.symbol)"
    case (nil, nil): return ""
    }
  }
}
