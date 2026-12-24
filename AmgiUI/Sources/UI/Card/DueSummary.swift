//
//  DueSummary.swift
//  UI
//

public import SwiftUI
import Theme

/// What is due, split into Anki's three kinds. The label says what each number
/// means, so the colour is never the only clue.
public struct DueSummary: View {
    private let newCount: Int
    private let learnCount: Int
    private let reviewCount: Int

    @Environment(\.palette) private var palette

    public init(newCount: Int, learnCount: Int, reviewCount: Int) {
        self.newCount = newCount
        self.learnCount = learnCount
        self.reviewCount = reviewCount
    }

    public var body: some View {
        HStack(alignment: .top) {
            column(L("New"), newCount, palette.cardStateNew)
            column(L("Learning"), learnCount, palette.cardStateLearning)
            column(L("To Review"), reviewCount, palette.cardStateReview)
        }
    }

    private func column(_ title: String, _ count: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(count, format: .number)
                .amgiFont(.displayHero)
                .monospacedDigit()
                .foregroundStyle(count > 0 ? color : palette.textTertiary)
                .contentTransition(.numericText())
            Text(title)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
