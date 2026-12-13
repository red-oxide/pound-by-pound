// SPDX-FileCopyrightText: 2026 Chris Palmer <chris@red-oxide.org>
// SPDX-License-Identifier: MPL-2.0

import SeventhInningCore
import SwiftUI

/// A reached milestone: confetti, what you did, and a card to share.
struct CelebrationView: View {
  @Environment(\.dismiss) private var dismiss
  let goal: Goal
  let milestone: Milestone
  let unit: WeightUnit
  /// Confetti when it was just reached; none when opened later to share.
  var celebrate = true

  @State private var shareImage: Image?

  var body: some View {
    NavigationStack {
      VStack(spacing: 24) {
        Spacer()
        ShareCard(goal: goal, milestone: milestone, unit: unit)
          .frame(width: 300, height: 300)
          .clipShape(RoundedRectangle(cornerRadius: 28))
          .shadow(radius: 12, y: 6)
          .accessibilityElement(children: .combine)
        Text(encouragement)
          .font(.title3)
          .multilineTextAlignment(.center)
          .padding(.horizontal)
        Spacer()
        if let shareImage {
          ShareLink(
            item: shareImage,
            preview: SharePreview(title, image: shareImage)
          ) {
            Label("Share", systemImage: "square.and.arrow.up")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
          .padding(.horizontal)
        }
        Text("The card shows how far you've come, not your weight.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      .padding(.bottom)
      .overlay {
        if celebrate { ConfettiView() }
      }
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .task { shareImage = render() }
  }

  private var title: String {
    milestone.kind == .goal
      ? "Goal reached!"
      : "Milestone: \(milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit))"
  }

  private var encouragement: String {
    milestone.kind == .goal
      ? "You reached your goal. Every pound of it was yours."
      : "Another milestone down. Pound by pound, it adds up."
  }

  /// The card at 1080 × 1080 for sharing.
  @MainActor private func render() -> Image? {
    let renderer = ImageRenderer(
      content: ShareCard(goal: goal, milestone: milestone, unit: unit)
        .frame(width: 360, height: 360))
    renderer.scale = 3
    return renderer.uiImage.map { Image(uiImage: $0) }
  }
}

/// The shareable square: the milestone and the change since the start, in the
/// app's colours. Leaves out the weight itself.
struct ShareCard: View {
  let goal: Goal
  let milestone: Milestone
  let unit: WeightUnit

  private static let navy = Color(red: 14 / 255, green: 26 / 255, blue: 43 / 255)
  private static let cream = Color(red: 244 / 255, green: 239 / 255, blue: 227 / 255)
  private static let orange = Color(red: 240 / 255, green: 138 / 255, blue: 36 / 255)

  var body: some View {
    let progress = min(max(goal.progress(at: milestone.targetKilograms), 0), 1)
    ZStack {
      Self.navy
      Circle()
        .stroke(Self.cream.opacity(0.18), lineWidth: 18)
        .padding(36)
      Circle()
        .trim(from: 0, to: progress)
        .stroke(Self.orange, style: StrokeStyle(lineWidth: 18, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .padding(36)
      VStack(spacing: 6) {
        Image(systemName: milestone.kind == .goal ? "flag.checkered" : "flag.fill")
          .font(.system(size: 28))
          .foregroundStyle(Self.orange)
        Text(milestone.kind == .goal ? "Goal reached" : "Milestone reached")
          .font(.system(size: 15, weight: .semibold, design: .rounded))
          .foregroundStyle(Self.cream.opacity(0.7))
        Text(
          milestone.kind == .goal
            ? "\(Int((progress * 100).rounded()))%"
            : milestone.title(mode: goal.milestoneMode, isLoss: goal.isLoss, unit: unit)
        )
        .font(.system(size: 30, weight: .heavy, design: .rounded))
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.5)
        .lineLimit(2)
        .foregroundStyle(Self.cream)
        Text(unit.formatDelta(milestone.targetKilograms - goal.startKilograms))
          .font(.system(size: 22, weight: .bold, design: .rounded))
          .foregroundStyle(Self.orange)
        Text(goal.bodyWeightChangeText(at: milestone.targetKilograms))
          .font(.system(size: 13, weight: .semibold, design: .rounded))
          .foregroundStyle(Self.cream.opacity(0.7))
        Text("Pound by Pound")
          .font(.system(size: 12, weight: .semibold, design: .rounded))
          .foregroundStyle(Self.cream.opacity(0.5))
          .padding(.top, 6)
      }
      .padding(.horizontal, 70)
    }
    .environment(\.colorScheme, .dark)
  }
}

/// Falling confetti for a few seconds. Skipped when Reduce Motion is on.
struct ConfettiView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var start = Date.now
  @State private var pieces = (0..<90).map { _ in Piece.random() }

  struct Piece {
    var x: Double
    var delay: Double
    var speed: Double
    var wobble: Double
    var spin: Double
    var size: CGSize
    var color: Color

    static func random() -> Piece {
      Piece(
        x: .random(in: 0...1), delay: .random(in: 0...0.8), speed: .random(in: 0.25...0.45),
        wobble: .random(in: 2...5), spin: .random(in: -6...6),
        size: CGSize(width: .random(in: 6...10), height: .random(in: 10...16)),
        color: [.orange, .green, .yellow, .pink, .blue, .mint].randomElement()!)
    }
  }

  var body: some View {
    if !reduceMotion {
      TimelineView(.animation) { context in
        let elapsed = context.date.timeIntervalSince(start)
        Canvas { canvas, size in
          for piece in pieces {
            let age = elapsed - piece.delay
            guard age > 0, age < 4 else { continue }
            let y = -20 + age * piece.speed * size.height
            guard y < size.height + 20 else { continue }
            let x = piece.x * size.width + sin(age * piece.wobble) * 18
            var copy = canvas
            copy.opacity = age > 3.2 ? max(0, (4 - age) / 0.8) : 1
            copy.translateBy(x: x, y: y)
            copy.rotate(by: .radians(age * piece.spin))
            copy.fill(
              Path(
                CGRect(
                  x: -piece.size.width / 2, y: -piece.size.height / 2,
                  width: piece.size.width, height: piece.size.height)),
              with: .color(piece.color))
          }
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .ignoresSafeArea()
    }
  }
}
