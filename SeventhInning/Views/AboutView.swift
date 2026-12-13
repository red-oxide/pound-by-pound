// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SwiftUI

/// Facts about this build, used by About and by issue reports.
enum AppInfo {
  static let repository = URL(string: "https://github.com/red-oxide/seventh-inning")!
  static let privacyPolicy = URL(string: "https://red-oxide.org/privacy/pound-by-pound/")!
  static let license = URL(string: "https://mozilla.org/MPL/2.0/")!
  static let email = "chris@red-oxide.org"

  static var name: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "App"
  }
  static var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
  }
  static var build: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
  }
  static var fullVersion: String { "\(version) (\(build))" }

  /// The hardware identifier, such as "iPhone17,1".
  static var device: String {
    var info = utsname()
    uname(&info)
    return withUnsafeBytes(of: &info.machine) { raw in
      String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
  }
  static var system: String {
    "iOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
  }

  enum Report: String {
    case bug, feature
    var template: String { rawValue + ".yml" }
  }

  /// A new GitHub issue from the repository's form, with this build's details
  /// already filled in.
  static func issueURL(_ kind: Report) -> URL {
    var parts = URLComponents(
      url: repository.appending(path: "issues/new"), resolvingAgainstBaseURL: false)!
    var items = [URLQueryItem(name: "template", value: kind.template)]
    if kind == .bug {
      items += [
        URLQueryItem(name: "version", value: fullVersion),
        URLQueryItem(name: "device", value: "\(device), \(system)"),
      ]
    }
    parts.queryItems = items
    return parts.url!
  }

  /// An email with this build's details, for people without a GitHub account.
  static var emailURL: URL {
    var parts = URLComponents()
    parts.scheme = "mailto"
    parts.path = email
    parts.queryItems = [
      URLQueryItem(name: "subject", value: "\(name) feedback"),
      URLQueryItem(
        name: "body",
        value: "\n\n—\n\(name) \(fullVersion)\n\(device), \(system)"),
    ]
    return parts.url!
  }
}

struct AboutView: View {
  var body: some View {
    Form {
      Section {
        VStack(spacing: 6) {
          Image(systemName: "scalemass.fill")
            .font(.system(size: 44))
            .foregroundStyle(.orange)
            .accessibilityHidden(true)
          Text(AppInfo.name).font(.title2.bold())
          Text("Version \(AppInfo.fullVersion)")
            .font(.subheadline).foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        Text(
          "Tracks your weight from Apple Health, splits your goal into milestones and forecasts when you'll reach each one. Your data stays on your phone and in Apple Health."
        )
        .font(.callout)
      }

      Section {
        HealthDisclaimer()
      }

      ReportSection()

      Section("More") {
        Link(destination: AppInfo.privacyPolicy) {
          Label("Privacy policy", systemImage: "hand.raised")
        }
        Link(destination: AppInfo.repository) {
          Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
        }
        Link(destination: AppInfo.license) {
          LabeledContent {
            Text("MPL-2.0")
          } label: {
            Label("License", systemImage: "doc.text")
          }
        }
      }

      Section {
        EmptyView()
      } footer: {
        Text("Made by Chris Palmer · red-oxide.org")
          .frame(maxWidth: .infinity)
      }
    }
    .navigationTitle("About")
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// Ways to report a problem or ask for something, shared by About and Settings.
struct ReportSection: View {
  var body: some View {
    Section {
      Link(destination: AppInfo.issueURL(.bug)) {
        Label("Report a problem", systemImage: "ladybug")
      }
      Link(destination: AppInfo.issueURL(.feature)) {
        Label("Suggest a feature", systemImage: "lightbulb")
      }
      Link(destination: AppInfo.emailURL) {
        Label("Email the developer", systemImage: "envelope")
      }
    } header: {
      Text("Feedback")
    } footer: {
      Text(
        "Problems and ideas open on GitHub with your app version and device filled in. No GitHub account? Email works too. Please don't include your weight or other health data unless you want it public."
      )
    }
  }
}
