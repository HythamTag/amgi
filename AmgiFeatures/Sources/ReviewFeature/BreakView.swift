//
//  BreakView.swift
//  ReviewFeature
//

import AppCore
import Foundation
import ReviewCore
import SwiftUI
import Theme
import UI

/// Comes in place of the next card, never over one: nothing half-written is
/// covered, and no card waits with a running clock.
struct BreakView: View {
    let clock: BreakClock
    let onGoOn: () -> Void
    let onStop: () -> Void

    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize: CGFloat = 44
    @State private var end: Date?
    @State private var isOver = false

    private static let length: TimeInterval = 5 * 60

    var body: some View {
        VStack(spacing: AmgiSpacing.xl) {
            Image(systemName: "cup.and.saucer")
                .font(.system(size: iconSize))
                .foregroundStyle(palette.accent)
                .accessibilityHidden(true)
            if let end { resting(until: end) } else { question }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.background)
        .task(id: end) {
            guard let end else { return }
            // Also right when the iPad slept in between.
            try? await Task.sleep(for: .seconds(max(end.timeIntervalSinceNow, 0)), clock: .continuous)
            if !Task.isCancelled { isOver = true }
        }
        .sensoryFeedback(.success, trigger: isOver)
    }

    private var question: some View {
        Group {
            VStack(spacing: AmgiSpacing.sm) {
                title(L("Time for a Break"))
                Text("\(L("\(clock.minutes) minutes")), \(L("\(clock.cards) cards")). Stand up and drink something.", bundle: .module)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textSecondary)
            }
            VStack(spacing: AmgiSpacing.md) {
                Button(L("Break, 5 Minutes")) { end = .now + Self.length }
                    .buttonStyle(AmgiPrimaryButtonStyle())
                    .accessibilityIdentifier("break.start")
                goOn
                Button(L("Stop for Today"), action: onStop).buttonStyle(.bordered)
            }
            Text("You can change this in Settings → While I Study.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    @ViewBuilder
    private func resting(until end: Date) -> some View {
        if isOver {
            title(L("Ready for the Next Card?"))
            Button(L("Go On"), action: onGoOn)
                .buttonStyle(AmgiPrimaryButtonStyle())
        } else {
            Text(timerInterval: Date.now...max(end, .now))
                .amgiFont(.displayHero)
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
            goOn
        }
    }

    private var goOn: some View {
        Button(L("Go On"), action: onGoOn)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("break.goOn")
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .amgiFont(.sectionHeading)
            .foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}
