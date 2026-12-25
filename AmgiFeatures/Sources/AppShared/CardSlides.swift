//
//  CardSlides.swift
//  AppShared
//

public import AnkiKit
public import SwiftUI

/// Supplies the slide of a card to the study screen, which knows nothing about
/// folders and documents.
///
/// As with `LookupPopupProviding`, a conforming type has no stored properties.
@MainActor
public protocol CardSlideProviding {
    /// Whether there is any document a card could belong to.
    func hasSlides() async -> Bool
    /// - Parameters:
    ///   - isRevealed: a slide can give the answer away, so it waits.
    ///   - isCovering: set while the whole document covers the study screen.
    ///   - isMissing: set while a card has no slide. The panel is only a line
    ///     then, and the card can have its room. `nil` where there is no card
    ///     beside it.
    func panel(
        note: NoteID, isRevealed: Bool, isCovering: Binding<Bool>, isMissing: Binding<Bool>?, onClose: @escaping () -> Void
    ) -> AnyView
}

public extension EnvironmentValues {
    /// `nil` means that cards have no slides here, as in a preview.
    @Entry var cardSlides: (any CardSlideProviding)? = nil
}
