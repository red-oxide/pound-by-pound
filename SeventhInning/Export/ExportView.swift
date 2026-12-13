// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import MessageUI
import SeventhInningCore
import SwiftUI

/// Pick a date range and what to include, then share the files or email them to
/// yourself.
struct ExportView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @AppStorage("exportEmail") private var email = ""
  @State private var options = ExportOptions()
  @State private var sharing: SharedFiles?
  @State private var mailing: SharedFiles?
  @State private var error: String?

  /// Files made for one share or email.
  struct SharedFiles: Identifiable {
    let id = UUID()
    let files: [URL]
    let summary: String
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Dates") {
          Picker("Range", selection: $options.range) {
            ForEach(ExportRange.allCases) { range in
              Text(range.title).tag(range)
            }
          }
          if options.range == .custom {
            DatePicker(
              "From", selection: $options.customFrom, in: ...Date.now,
              displayedComponents: .date)
            DatePicker(
              "To", selection: $options.customTo, in: ...Date.now, displayedComponents: .date)
          }
          LabeledContent("Weigh-ins", value: "\(rowCount)")
        }

        Section {
          Toggle("PDF report", isOn: $options.pdf)
          Toggle("Spreadsheet (CSV)", isOn: $options.csv)
        } header: {
          Text("Files")
        } footer: {
          Text(
            "The report is for reading and printing. The spreadsheet opens in Numbers, Excel or Google Sheets, with a second file for milestones."
          )
        }

        if options.pdf {
          Section {
            Toggle("Summary and forecast", isOn: $options.summary)
            Toggle("Milestones", isOn: $options.milestones)
            Toggle("Table of weigh-ins", isOn: $options.table)
          } header: {
            Text("In the report")
          }

          Section {
            ForEach(model.availableMetrics) { metric in
              Toggle(metric.title, isOn: chartBinding(metric))
            }
            if !options.charts.isEmpty {
              Toggle("Trend line", isOn: $options.showTrend)
              if options.charts.contains(.weight) {
                Toggle("Goal line", isOn: $options.showGoalLine)
              }
            }
          } header: {
            Text("Charts")
          } footer: {
            Text("Each chart shows the readings in your date range, with the trend line over them.")
          }
        }

        if options.csv || (options.pdf && options.table) {
          Section {
            ForEach(ExportField.allCases) { field in
              Toggle(field.title, isOn: fieldBinding(field))
            }
          } header: {
            Text("Columns")
          } footer: {
            Text("Date and time always come first. Body weight change is since your goal's start.")
          }
        }

        Section {
          TextField("Your email", text: $email)
            .textContentType(.emailAddress)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Button {
            run(.mail)
          } label: {
            Label("Email to myself", systemImage: "envelope")
          }
          .disabled(!options.hasSomething)
          Button {
            run(.share)
          } label: {
            Label("Share or save…", systemImage: "square.and.arrow.up")
          }
          .disabled(!options.hasSomething)
        } header: {
          Text("Send")
        } footer: {
          Text(
            "Email uses the Mail app. Share or save opens the share sheet, for Messages, other mail apps, AirDrop or Save to Files."
          )
        }
      }
      .navigationTitle("Export")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Done") { dismiss() }
        }
      }
      .sheet(item: $sharing) { shared in
        ActivityView(items: shared.files)
          .presentationDetents([.medium, .large])
      }
      .sheet(item: $mailing) { shared in
        MailView(
          recipient: email.trimmingCharacters(in: .whitespaces),
          subject:
            "\(AppInfo.name) export, \(Date.now.formatted(date: .abbreviated, time: .omitted))",
          body: shared.summary,
          attachments: shared.files
        )
        .ignoresSafeArea()
      }
      .alert(
        "Couldn't export",
        isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(error ?? "")
      }
    }
  }

  private var rowCount: Int {
    let (from, to) = options.bounds(goal: model.goal)
    return model.samples.count { sample in
      (from.map { sample.date >= $0 } ?? true) && (to.map { sample.date < $0 } ?? true)
    }
  }

  private enum Destination { case mail, share }

  /// Builds the files, then emails or shares them. Email falls back to the share
  /// sheet when the Mail app isn't set up.
  private func run(_ destination: Destination) {
    do {
      let output = try ExportBuilder(model: model, options: options).build()
      let shared = SharedFiles(files: output.files, summary: output.summary)
      if destination == .mail, MFMailComposeViewController.canSendMail() {
        mailing = shared
      } else {
        sharing = shared
      }
    } catch {
      self.error = error.localizedDescription
    }
  }

  private func chartBinding(_ metric: BodyMetric) -> Binding<Bool> {
    Binding(
      get: { options.charts.contains(metric) },
      set: { on in
        if on { options.charts.insert(metric) } else { options.charts.remove(metric) }
      })
  }

  private func fieldBinding(_ field: ExportField) -> Binding<Bool> {
    Binding(
      get: { options.fields.contains(field) },
      set: { on in
        if on { options.fields.insert(field) } else { options.fields.remove(field) }
      })
  }
}
