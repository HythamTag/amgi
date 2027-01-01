//
//  CardPreview.swift
//  AppShared
//
//  Created on 24.12.2026.
//

public import SwiftUI

/// Draws one side of a card for features that must not import `ReviewFeature`,
/// which owns the card's web view. Conforming types have no stored properties,
/// for the reason given at `LookupPopupProviding`.
@MainActor
public protocol CardPreviewProviding {
    func card(html: String, css: String, isAnswerSide: Bool, ordinal: UInt32) -> AnyView
}

public extension EnvironmentValues {
    /// Supplied by the app root; `nil` in a preview or a test host.
    @Entry var cardPreview: (any CardPreviewProviding)? = nil
    /// Only previews with app-authored action buttons supply this callback.
    @Entry var onPreviewAction: (@MainActor @Sendable (String, String) -> Void)? = nil
    /// Called when a card is really on the screen. Until then it is empty paper.
    @Entry var onCardShown: (@MainActor @Sendable () -> Void)? = nil
}
