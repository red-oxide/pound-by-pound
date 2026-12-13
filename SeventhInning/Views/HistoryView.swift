// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

/// Which weigh-ins History shows.
enum HistoryRange: Hashable {
  case all
  case lastDays(Int)
  case thisYear
  case custom

  struct Preset: Identifiable {
    let range: HistoryRange
    let title: String
    var id: HistoryRange { range }
  }

  static let presets = [
    Preset(range: .all, title: "All"),
    Preset(range: .lastDays(7), title: "Last 7 days"),
    Preset(range: .lastDays(30), title: "Last 30 days"),
    Preset(range: .lastDays(90), title: "Last 90 days"),
    Preset(range: .thisYear, title: "This year"),
  ]
}

struct HistoryView: View {
  @Environment(AppModel.self) private var model
  @State private var showingAdd = false
  @State private var range = HistoryRange.all
  @State private var customFrom = Calendar.current.date(byAdding: .month, value: -1, to: .now)!
  @State private var customTo = Date.now
  @State private var showingCustomRange = false
  @State private var showingExport = false

  /// Start (inclusive) and end (exclusive) of the chosen range; nil for open-ended.
  private var bounds: (from: Date?, to: Date?) {
    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now)
    switch range {
    case .all:
      return (nil, nil)
    case .lastDays(let days):
      return (calendar.date(byAdding: .day, value: -(days - 1), to: today), nil)
    case .thisYear:
      return (calendar.dateInterval(of: .year, for: .now)?.start, nil)
    case .custom:
      let from = calendar.startOfDay(for: min(customFrom, customTo))
      let to = calendar.date(
        byAdding: .day, value: 1, to: calendar.startOfDay(for: max(customFrom, customTo)))
      return (from, to)
    }
  }

  private var shown: [WeightSample] {
    let (from, to) = bounds
    return model.samples.filter { sample in
      (from.map { sample.date >= $0 } ?? true) && (to.map { sample.date < $0 } ?? true)
    }.reversed()
  }

  private var rangeTitle: String {
    if case .custom = range {
      let from = min(customFrom, customTo).formatted(.dateTime.month(.abbreviated).day().year())
      let to = max(customFrom, customTo).formatted(.dateTime.month(.abbreviated).day().year())
      return "\(from) – \(to)"
    }
    return HistoryRange.presets.first { $0.range == range }?.title ?? "All"
  }

  var body: some View {
    let shown = shown
    NavigationStack {
      List {
        if range != .all {
          Section {
            HStack {
              Text("\(rangeTitle) · \(shown.count) weigh-in\(shown.count == 1 ? "" : "s")")
                .font(.subheadline)
                .foregroundStyle(.secondary)
              Spacer()
              Button("Show all") { range = .all }
                .font(.subheadline)
            }
          }
        }
        ForEach(shown) { sample in
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.unit.format(sample.kilograms)).font(.headline)
                if let goal = model.goal, sample.date >= goal.startDate {
                  Text(BodyWeightPercent.format(goal.bodyWeightChangePercent(at: sample.kilograms)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(goal.bodyWeightChangeText(at: sample.kilograms))
                }
              }
              Text(
                sample.date,
                format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
              )
              .font(.caption)
              .foregroundStyle(.secondary)
              if let pregnancy = model.pregnancies.containing(sample.date) {
                Label(
                  "Pregnancy · week \(pregnancy.weekNumber(at: sample.date)) · \(model.unit.formatDelta(pregnancy.gain(at: sample.kilograms)))",
                  systemImage: "heart"
                )
                .font(.caption)
                .foregroundStyle(.pink)
              }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
              if let fat = sample.bodyFatPercent {
                Text("\(fat.formatted(.number.precision(.fractionLength(1))))% fat")
                  .font(.subheadline)
              }
              if let lean = sample.leanKilograms {
                Text("\(model.unit.format(lean)) lean")
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
              Text(sample.sourceName).font(.caption).foregroundStyle(.secondary)
            }
          }
          .swipeActions {
            if sample.isFromThisApp {
              Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await model.delete(sample) }
              }
            }
          }
        }
      }
      .overlay {
        if model.samples.isEmpty {
          ContentUnavailableView("No weigh-ins", systemImage: "scalemass")
        } else if shown.isEmpty {
          ContentUnavailableView {
            Label("No weigh-ins in this range", systemImage: "calendar")
          } actions: {
            Button("Show all") { range = .all }
          }
        }
      }
      .navigationTitle("History")
      .refreshable { await model.refresh() }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Menu {
            Picker("Show", selection: $range) {
              ForEach(HistoryRange.presets) { preset in
                Text(preset.title).tag(preset.range)
              }
            }
            Button("Custom range…", systemImage: "calendar") { showingCustomRange = true }
          } label: {
            Label(
              "Filter by date",
              systemImage: range == .all
                ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
          }
        }
        ToolbarItem(placement: .primaryAction) {
          Button("Add weight", systemImage: "plus") { showingAdd = true }
        }
        ToolbarItem(placement: .secondaryAction) {
          Button("Export", systemImage: "square.and.arrow.up") { showingExport = true }
        }
      }
      .sheet(isPresented: $showingAdd) { AddEntryView() }
      .sheet(isPresented: $showingExport) { ExportView() }
      .sheet(isPresented: $showingCustomRange) {
        NavigationStack {
          Form {
            DatePicker("From", selection: $customFrom, in: ...Date.now, displayedComponents: .date)
            DatePicker("To", selection: $customTo, in: ...Date.now, displayedComponents: .date)
          }
          .navigationTitle("Custom range")
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("Cancel") { showingCustomRange = false }
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("Show") {
                range = .custom
                showingCustomRange = false
              }
            }
          }
        }
        .presentationDetents([.medium])
      }
    }
  }
}

struct AddEntryView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var date = Date.now
  @State private var weight: Double?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          DatePicker("Date", selection: $date, in: ...Date.now)
          LabeledContent("Weight") {
            HStack {
              TextField(
                model.unit.symbol, value: $weight, format: .number.precision(.fractionLength(0...1))
              )
              .keyboardType(.decimalPad)
              .multilineTextAlignment(.trailing)
              Text(model.unit.symbol).foregroundStyle(.secondary)
            }
          }
        } footer: {
          Text(
            "Weigh-ins from a smart scale that syncs to Apple Health arrive automatically. Use this for any reading taken elsewhere; it's saved to Apple Health."
          )
        }
      }
      .navigationTitle("Add weight")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            guard let weight else { return }
            Task {
              await model.addWeight(weight, on: date)
              dismiss()
            }
          }
          .disabled((weight ?? 0) <= 0)
        }
      }
      .onAppear {
        if weight == nil, let latest = model.latestKilograms {
          weight = (model.unit.fromKilograms(latest) * 10).rounded() / 10
        }
      }
    }
    .presentationDetents([.medium])
  }
}
