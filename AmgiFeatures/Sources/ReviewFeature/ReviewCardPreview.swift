//
//  ReviewCardPreview.swift
//  ReviewFeature
//
//  Created on 24.12.2026.
//

import AppShared
import ReviewCore
package import SwiftUI

/// A card as the review screen draws it, but silent and without lookup.
package struct ReviewCardPreview: CardPreviewProviding {
    package init() {}

    package func card(html: String, css: String, isAnswerSide: Bool, ordinal: UInt32) -> AnyView {
        AnyView(CardWebView(
            html: strippingTypedAnswerPlaceholders(from: html),
            cardCSS: css,
            autoplayEnabled: false,
            isAnswerSide: isAnswerSide,
            cardOrdinal: ordinal
        ))
    }
}
