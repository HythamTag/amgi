//
//  HintPanel.swift
//  ReviewFeature
//

import AppShared
import ReviewCore
import SwiftUI
import Theme

/// The first steps of the answer, one more with every tap.
struct HintPanel: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette
    @ScaledMetric private var height: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            HStack {
                Text("Hint \(session.hintsShown) of \(session.hintCount)", bundle: .module)
                    .amgiFont(.captionBold, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                if session.hintsShown < session.hintCount {
                    Button(L("Next Hint")) { session.showHint() }
                        .amgiFont(.bodyEmphasis)
                        .accessibilityIdentifier("review.hint.next")
                }
            }
            ReviewCardPreview()
                .card(html: session.hintHTML, css: session.cardCSS, isAnswerSide: true, ordinal: session.currentCardOrdinal)
                .frame(height: height)
                .clipShape(.rect(cornerRadius: AmgiRadius.small))
            Text("After a hint, \u{201C}Easy\u{201D} is not offered.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(AmgiSpacing.md)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
        .overlay { RoundedRectangle(cornerRadius: AmgiRadius.card).strokeBorder(palette.border, lineWidth: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review.hint.panel")
    }
}
