//
//  CardFace.swift
//  AppShared
//

package import AnkiKit
import Foundation
package import SwiftUI
import Theme

/// A whole card, question and answer, drawn as in study.
package struct CardFace: View {
    private let card: RenderedCard?
    private let css: String?
    private let ordinal: UInt32

    @State private var isShown = false
    @State private var isLate = false
    @Environment(\.cardPreview) private var cardPreview
    @Environment(\.onCardShown) private var onCardShown
    @Environment(\.palette) private var palette

    /// - Parameters:
    ///   - card: `nil` while it is still being drawn.
    ///   - css: the style to use in place of the card's own.
    package init(card: RenderedCard?, css: String? = nil, ordinal: UInt32 = 0) {
        self.card = card
        self.css = css
        self.ordinal = ordinal
    }

    package var body: some View {
        if let card {
            cardPreview?.card(html: Self.whole(card), css: css ?? card.cardCSS, isAnswerSide: true, ordinal: ordinal)
                .environment(\.onCardShown) {
                    isShown = true
                    onCardShown?()
                }
                .overlay { if isLate, !isShown { words(of: card) } }
                .task {
                    try? await Task.sleep(for: .milliseconds(400))
                    isLate = !Task.isCancelled
                }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The first card after a while takes longer to draw. Its words are there
    /// meanwhile, so nobody looks at empty paper.
    private func words(of card: RenderedCard) -> some View {
        ScrollView {
            Text(verbatim: CardText.readable(Self.whole(card)))
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(AmgiSpacing.lg)
                .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .accessibilityHidden(true)
    }

    /// Most answers repeat their question. For the others it is put on top.
    package static func whole(_ card: RenderedCard) -> String {
        let question = words(card.frontHTML)
        if question.isEmpty || words(card.backHTML).contains(question) { return card.backHTML }
        return card.frontHTML + "<hr id=answer>" + card.backHTML
    }

    private static func words(_ html: String) -> String {
        html.replacing(/(?s)<(style|script)\b.*?<\/\1>|<[^>]*>|\[sound:[^\]]*\]|\[anki:[^\]]*\]/, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
