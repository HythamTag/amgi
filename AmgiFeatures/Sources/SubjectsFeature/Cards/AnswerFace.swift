//
//  AnswerFace.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI

/// Words with real formulas, drawn like the side of a card.
struct AnswerFace: View {
    let html: String

    @Environment(\.cardPreview) private var cardPreview

    /// Of the page behind it, so that it does not look like a card.
    private static let look = """
        .card { font: 17px/1.5 -apple-system, sans-serif; text-align: start; max-width: 640px; margin: 0 auto; padding: 4px 8px; }
        .question { font-weight: 600; }
        p, li { margin: 0.5em 0; }
        table { width: 100%; border-collapse: collapse; margin: 0.75em 0; }
        th, td { border: 1px solid rgba(128, 128, 128, 0.35); padding: 6px 8px; text-align: start; }
        .answer-table { overflow-x: auto; }
        .katex { direction: ltr; unicode-bidi: isolate; display: inline-block; }
        svg { max-width: 100%; height: auto; }
        hr { border: 0; border-top: 1px solid rgba(128, 128, 128, 0.4); margin: 1.2em 0; }
        """

    var body: some View { cardPreview?.card(html: html, css: Self.look, isAnswerSide: true, ordinal: 0) }
}
