// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

struct HistoryView: View {
  @Environment(AppModel.self) private var model
  @State private var showingAdd = false

  var body: some View {
    NavigationStack {
      List {
        ForEach(model.samples.reversed()) { sample in
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(model.unit.format(sample.kilograms)).font(.headline)
              Text(
                sample.date,
                format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()
              )
              .font(.caption)
              .foregroundStyle(.secondary)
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
        }
      }
      .navigationTitle("History")
      .refreshable { await model.refresh() }
      .toolbar {
        Button("Add weight", systemImage: "plus") { showingAdd = true }
      }
      .sheet(isPresented: $showingAdd) { AddEntryView() }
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
