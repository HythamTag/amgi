//
//  DeckPage.swift
//  DecksFeature
//

package import AnkiKit
package import SwiftUI

/// The page of a deck for other screens. It needs a `NavigationStack` around
/// it, for the subdecks.
package struct DeckPage: View {
    private let deck: DeckInfo
    private let title: String?
    private let actions: LibraryActions

    /// - Parameter title: instead of the name of the deck.
    package init(
        deck: DeckInfo, title: String? = nil,
        onStudy: @escaping (DeckID) -> Void, onShowCards: @escaping (DeckInfo) -> Void
    ) {
        self.deck = deck
        self.title = title
        actions = LibraryActions(study: onStudy, showCards: onShowCards)
    }

    package var body: some View {
        DeckDetailView(deck: deck, title: title)
            .environment(\.libraryActions, actions)
            .navigationDestination(for: DeckInfo.self) { [actions] deck in
                DeckDetailView(deck: deck).environment(\.libraryActions, actions)
            }
    }
}
