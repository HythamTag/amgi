//
//  RatingBar.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 20.07.2026.
//

import SwiftUI
import Theme
import AnkiKit

/// The four answer buttons with the time until the card comes back. Colour
/// only supports the label, it never carries the meaning alone.
struct RatingBar: View {
    let intervals: [Rating: String]
    let showIntervals: Bool
    let isDisabled: Bool
    let shortcutsEnabled: Bool
    /// Not after a hint. It keeps its place, so that no finger lands on another answer.
    var offersEasy = true
    let onRate: (Rating) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct Choice {
        let rating: Rating
        let label: String
        let key: Character
    }

    private var choices: [Choice] {
        [
            Choice(rating: .again, label: L("Again"), key: "1"),
            Choice(rating: .hard, label: L("Hard"), key: "2"),
            Choice(rating: .good, label: L("Good"), key: "3"),
            Choice(rating: .easy, label: L("Easy"), key: "4"),
        ]
    }

    private func color(for rating: Rating) -> Color {
        switch rating {
        case .again: palette.danger
        case .hard: palette.warning
        case .good: palette.positive
        case .easy: palette.info
        }
    }

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Grid(horizontalSpacing: AmgiSpacing.sm, verticalSpacing: AmgiSpacing.sm) {
                GridRow {
                    button(choices[0])
                    button(choices[1])
                }
                GridRow {
                    button(choices[2])
                    button(choices[3])
                }
            }
        } else {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(choices, id: \.rating) { button($0) }
            }
        }
    }

    /// In a round that does not count, a known card is simply done. The engine
    /// says that in brackets.
    private func time(_ rating: Rating) -> String? {
        intervals[rating].map { $0 == "(end)" ? L("done") : $0 }
    }

    private func button(_ choice: Choice) -> some View {
        Button {
            onRate(choice.rating)
        } label: {
            VStack(spacing: AmgiSpacing.xxs) {
                Text(choice.label)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                if showIntervals {
                    Text(time(choice.rating) ?? " ")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: ReviewControl.labelHeight)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: AmgiRadius.control))
        .tint(color(for: choice.rating))
        // The system fill is translucent, and card text scrolls underneath.
        .background(palette.surface, in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous))
        .disabled(isDisabled || (choice.rating == .easy && !offersEasy))
        .keyboardShortcut(
            shortcutsEnabled
                ? KeyboardShortcut(KeyEquivalent(choice.key), modifiers: [])
                : nil
        )
        .accessibilityLabel("\(choice.label)\(showIntervals ? L(", next in \(time(choice.rating) ?? "")") : "")")
    }
}

/// Shared by "Show Answer" and the answer buttons, so the card does not move
/// when one replaces the other.
enum ReviewControl {
    static let labelHeight: CGFloat = 40
    static let maxWidth: CGFloat = 640
}

#if DEBUG
#Preview("Rating bar") {
    RatingBar(
        intervals: [.again: "<1m", .hard: "8m", .good: "10m", .easy: "4d"],
        showIntervals: true,
        isDisabled: false,
        shortcutsEnabled: true,
        onRate: { _ in }
    )
    .padding()
}

#Preview("Rating bar · accessibility size") {
    RatingBar(
        intervals: [.again: "<1m", .hard: "8m", .good: "10m", .easy: "4d"],
        showIntervals: true,
        isDisabled: false,
        shortcutsEnabled: true,
        onRate: { _ in }
    )
    .padding()
    .dynamicTypeSize(.accessibility3)
}
#endif
