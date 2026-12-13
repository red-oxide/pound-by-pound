// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI
import WidgetKit

@main
struct SeventhInningWidgets: WidgetBundle {
  var body: some Widget {
    ProgressWidget()
    MilestoneWidget()
  }
}

// MARK: Timeline

struct ProgressEntry: TimelineEntry {
  let date: Date
  let snapshot: ProgressSnapshot?
}

/// The app pushes a new snapshot (and reloads timelines) after every weigh-in, so the
/// timeline only needs an occasional refresh to keep relative dates honest.
struct ProgressProvider: TimelineProvider {
  func placeholder(in context: Context) -> ProgressEntry {
    ProgressEntry(date: .now, snapshot: .sample)
  }

  func getSnapshot(in context: Context, completion: @escaping (ProgressEntry) -> Void) {
    let stored = SnapshotStore.load()
    completion(
      ProgressEntry(date: .now, snapshot: context.isPreview ? (stored ?? .sample) : stored))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<ProgressEntry>) -> Void) {
    let entry = ProgressEntry(date: .now, snapshot: SnapshotStore.load())
    completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(6 * 3600))))
  }
}

extension ProgressSnapshot {
  static let sample = ProgressSnapshot(
    updated: .now, unit: .pounds, isLoss: true,
    startKilograms: 104, targetKilograms: 86, currentKilograms: 97.5,
    nextMilestoneTitle: "50% of the way", nextMilestoneKilograms: 95,
    nextMilestoneProjected: .now.addingTimeInterval(24 * 86_400),
    goalProjected: .now.addingTimeInterval(120 * 86_400),
    milestonesReached: 2, milestonesTotal: 6
  )
}

// MARK: Look (matches the app icon)

enum Palette {
  static let night = Color(red: 0.055, green: 0.102, blue: 0.169)  // #0E1A2B
  static let cream = Color(red: 0.957, green: 0.937, blue: 0.890)  // #F4EFE3
  static let accent = Color(red: 0.941, green: 0.541, blue: 0.141)  // #F08A24
}

/// Ring that fills as you close in on the goal; the dial needle from the icon, simplified.
struct ProgressRing: View {
  let progress: Double
  var lineWidth: CGFloat = 10

  var body: some View {
    ZStack {
      Circle().stroke(Palette.cream.opacity(0.18), lineWidth: lineWidth)
      Circle()
        .trim(from: 0, to: progress)
        .stroke(Palette.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
        .rotationEffect(.degrees(-90))
    }
  }
}

struct EmptyStateView: View {
  var body: some View {
    VStack(spacing: 4) {
      Image(systemName: "scalemass")
      Text("Set a goal in Pound by Pound")
        .font(.caption)
        .multilineTextAlignment(.center)
    }
  }
}

private func percent(_ value: Double) -> String {
  "\(Int((value * 100).rounded()))%"
}

// MARK: Progress widget (home screen small + lock screen)

struct ProgressWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "ProgressWidget", provider: ProgressProvider()) { entry in
      ProgressWidgetView(snapshot: entry.snapshot)
    }
    .configurationDisplayName("Progress")
    .description("Your trend weight and how far you are toward your goal.")
    .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
  }
}

struct ProgressWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let snapshot: ProgressSnapshot?

  var body: some View {
    if let s = snapshot, let pregnancy = s.pregnancy {
      PregnancyWidgetView(pregnancy: pregnancy, unit: s.unit)
    } else {
      goalBody
    }
  }

  @ViewBuilder private var goalBody: some View {
    switch family {
    case .accessoryCircular: circular
    case .accessoryRectangular: rectangular
    case .accessoryInline: inline
    default: small
    }
  }

  private var small: some View {
    Group {
      if let s = snapshot {
        VStack(spacing: 6) {
          ZStack {
            ProgressRing(progress: s.progress, lineWidth: 9)
            VStack(spacing: 0) {
              Text(s.unit.number(s.currentKilograms))
                .font(.system(.title2, design: .rounded).weight(.bold))
                .minimumScaleFactor(0.6)
              Text(s.unit.symbol)
                .font(.caption2)
                .foregroundStyle(Palette.cream.opacity(0.7))
            }
          }
          Text(
            s.remainingKilograms == 0
              ? "Goal reached" : "\(s.unit.format(abs(s.remainingKilograms))) to go"
          )
          .font(.caption2.weight(.semibold))
          .lineLimit(1)
          .minimumScaleFactor(0.7)
          Text("\(BodyWeightPercent.format(s.bodyWeightChangePercent)) body weight")
            .font(.caption2)
            .foregroundStyle(Palette.cream.opacity(0.7))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      } else {
        EmptyStateView()
      }
    }
    .foregroundStyle(Palette.cream)
    .containerBackground(Palette.night, for: .widget)
  }

  private var circular: some View {
    Group {
      if let s = snapshot {
        Gauge(value: s.progress) {
          Image(systemName: "scalemass")
        } currentValueLabel: {
          Text(percent(s.progress))
        }
        .gaugeStyle(.accessoryCircularCapacity)
      } else {
        Image(systemName: "scalemass")
      }
    }
    .containerBackground(.clear, for: .widget)
  }

  private var rectangular: some View {
    VStack(alignment: .leading, spacing: 1) {
      if let s = snapshot {
        Text("\(s.unit.format(s.currentKilograms)) · \(percent(s.progress))")
          .font(.headline)
        Text("\(BodyWeightPercent.format(s.bodyWeightChangePercent)) body weight")
          .foregroundStyle(.secondary)
        if let title = s.nextMilestoneTitle {
          Text("Next: \(title)").lineLimit(1)
          if let date = s.nextMilestoneProjected {
            Text(date, format: .dateTime.month(.abbreviated).day())
              .foregroundStyle(.secondary)
          }
        } else {
          Text("Goal reached")
        }
      } else {
        Text("Pound by Pound").font(.headline)
        Text("Set a goal to start")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .containerBackground(.clear, for: .widget)
  }

  private var inline: some View {
    Group {
      if let s = snapshot {
        Text("\(percent(s.progress)) to goal · \(s.unit.format(s.currentKilograms))")
      } else {
        Text("Pound by Pound: set a goal")
      }
    }
    .containerBackground(.clear, for: .widget)
  }
}

// MARK: Milestone widget (home screen medium)

struct MilestoneWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "MilestoneWidget", provider: ProgressProvider()) { entry in
      MilestoneWidgetView(snapshot: entry.snapshot)
    }
    .configurationDisplayName("Next Milestone")
    .description("Progress, your next milestone and when you're on pace to hit your goal.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

struct MilestoneWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let snapshot: ProgressSnapshot?

  var body: some View {
    if let s = snapshot, let pregnancy = s.pregnancy {
      PregnancyWidgetView(pregnancy: pregnancy, unit: s.unit)
    } else if family == .systemSmall {
      small
    } else {
      medium
    }
  }

  /// The next milestone, its weight and date, and the milestone dots.
  private var small: some View {
    Group {
      if let s = snapshot {
        VStack(alignment: .leading, spacing: 4) {
          if let title = s.nextMilestoneTitle, let kg = s.nextMilestoneKilograms {
            Text("NEXT MILESTONE")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(Palette.accent)
            Text(title)
              .font(.headline)
              .lineLimit(2)
              .minimumScaleFactor(0.8)
            Text(s.unit.format(kg))
              .font(.subheadline)
              .foregroundStyle(Palette.cream.opacity(0.8))
            if let date = s.nextMilestoneProjected {
              Text(date, format: .dateTime.month(.abbreviated).day())
                .font(.title3.weight(.bold))
            }
          } else {
            Text("Goal reached")
              .font(.headline)
          }
          Spacer(minLength: 0)
          HStack(spacing: 3) {
            ForEach(0..<s.milestonesTotal, id: \.self) { index in
              Circle()
                .fill(index < s.milestonesReached ? Palette.accent : Palette.cream.opacity(0.25))
                .frame(width: 6, height: 6)
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      } else {
        EmptyStateView()
      }
    }
    .foregroundStyle(Palette.cream)
    .containerBackground(Palette.night, for: .widget)
  }

  private var medium: some View {
    Group {
      if let s = snapshot {
        HStack(spacing: 16) {
          ZStack {
            ProgressRing(progress: s.progress, lineWidth: 10)
            VStack(spacing: 0) {
              Text(percent(s.progress))
                .font(.system(.title2, design: .rounded).weight(.bold))
              Text(s.unit.format(s.currentKilograms))
                .font(.caption2)
                .foregroundStyle(Palette.cream.opacity(0.7))
              Text(BodyWeightPercent.format(s.bodyWeightChangePercent))
                .font(.caption2)
                .foregroundStyle(Palette.cream.opacity(0.7))
            }
          }
          .frame(width: 104, height: 104)

          VStack(alignment: .leading, spacing: 6) {
            if let title = s.nextMilestoneTitle, let kg = s.nextMilestoneKilograms {
              Text("NEXT MILESTONE")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Palette.accent)
              Text(title)
                .font(.headline)
                .lineLimit(1)
              HStack(spacing: 4) {
                Text(s.unit.format(kg))
                if let date = s.nextMilestoneProjected {
                  Text("·")
                  Text(date, format: .dateTime.month(.abbreviated).day())
                }
              }
              .font(.subheadline)
              .foregroundStyle(Palette.cream.opacity(0.8))
            } else {
              Text("Goal reached")
                .font(.headline)
            }

            Spacer(minLength: 0)

            HStack(spacing: 4) {
              ForEach(0..<s.milestonesTotal, id: \.self) { index in
                Circle()
                  .fill(index < s.milestonesReached ? Palette.accent : Palette.cream.opacity(0.25))
                  .frame(width: 7, height: 7)
              }
            }
            if let goalDate = s.goalProjected {
              Text(
                "Goal on pace for \(goalDate.formatted(.dateTime.month(.abbreviated).day().year()))"
              )
              .font(.caption)
              .foregroundStyle(Palette.cream.opacity(0.7))
              .lineLimit(1)
              .minimumScaleFactor(0.8)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      } else {
        EmptyStateView()
      }
    }
    .foregroundStyle(Palette.cream)
    .containerBackground(Palette.night, for: .widget)
  }
}

/// During a pregnancy, every widget shows the week and the gain against the
/// recommended range instead of the goal.
struct PregnancyWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let pregnancy: PregnancySnapshot
  let unit: WeightUnit

  private var range: String? {
    guard let low = pregnancy.recommendedLow, let high = pregnancy.recommendedHigh else {
      return nil
    }
    return "\(unit.number(low))–\(unit.format(high))"
  }

  private var inRange: Bool? {
    guard let low = pregnancy.recommendedLow, let high = pregnancy.recommendedHigh else {
      return nil
    }
    return pregnancy.gainKilograms >= low && pregnancy.gainKilograms <= high
  }

  var body: some View {
    switch family {
    case .accessoryCircular:
      VStack(spacing: 0) {
        Text("WK").font(.caption2)
        Text("\(pregnancy.week)").font(.title2.weight(.bold))
      }
      .containerBackground(.clear, for: .widget)
    case .accessoryInline:
      Text("Week \(pregnancy.week) · \(unit.formatDelta(pregnancy.gainKilograms))")
        .containerBackground(.clear, for: .widget)
    case .accessoryRectangular:
      VStack(alignment: .leading, spacing: 1) {
        Text("Week \(pregnancy.week) · \(unit.formatDelta(pregnancy.gainKilograms))")
          .font(.headline)
        if let range { Text("Recommended \(range)") }
        Text("Due \(pregnancy.dueDate.formatted(.dateTime.month(.abbreviated).day()))")
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .containerBackground(.clear, for: .widget)
    default:
      VStack(alignment: .leading, spacing: 4) {
        Text("WEEK \(pregnancy.week)")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(Palette.accent)
        Text(unit.formatDelta(pregnancy.gainKilograms))
          .font(.system(.title, design: .rounded).weight(.bold))
          .minimumScaleFactor(0.6)
        Text("so far").font(.caption2).foregroundStyle(Palette.cream.opacity(0.7))
        Spacer(minLength: 0)
        if let range {
          Text("Recommended \(range)")
            .font(.caption2)
            .foregroundStyle(Palette.cream.opacity(0.8))
            .lineLimit(2)
            .minimumScaleFactor(0.7)
        }
        if let inRange {
          Label(
            inRange ? "In range" : "Outside range",
            systemImage: inRange ? "checkmark.circle" : "info.circle"
          )
          .font(.caption2.weight(.semibold))
          .foregroundStyle(inRange ? Color.green : Palette.accent)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .foregroundStyle(Palette.cream)
      .containerBackground(Palette.night, for: .widget)
    }
  }
}
