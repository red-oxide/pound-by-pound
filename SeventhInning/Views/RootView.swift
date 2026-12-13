// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    @Bindable var model = model
    Group {
      if model.goal == nil && model.activePregnancy == nil {
        OnboardingView()
      } else {
        TabView {
          Tab("Today", systemImage: "scalemass") { DashboardView() }
          Tab("Milestones", systemImage: "flag.checkered") { MilestonesView() }
          Tab("History", systemImage: "list.bullet") { HistoryView() }
          Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
      }
    }
    .sheet(item: $model.celebration) { milestone in
      if let goal = model.goal {
        CelebrationView(goal: goal, milestone: milestone, unit: model.unit)
      }
    }
    .task { await model.refresh() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await model.refresh() } }
    }
    .alert(
      "Something went wrong",
      isPresented: Binding(
        get: { model.lastError != nil },
        set: { if !$0 { model.lastError = nil } }
      )
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(model.lastError ?? "")
    }
  }
}

/// Rounded card used on the dashboard.
struct Card<Content: View>: View {
  let title: String?
  @ViewBuilder let content: Content

  init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
    self.title = title
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if let title {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
      }
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding()
    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
  }
}
