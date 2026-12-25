//
//  DeckPart.swift
//  DecksFeature
//

package import AnkiKit
package import Foundation
package import SwiftUI
import AppShared
import Theme

/// What the page of a deck can show.
package enum DeckPart: Hashable, CaseIterable, Sendable {
    case cards, timing, progress

    package var title: String {
        switch self {
        case .cards: L("Cards")
        case .timing: L("Timing")
        case .progress: L("Progress")
        }
    }
}

/// What a deck row or page can ask the app to do, and what it can ask about.
package struct LibraryActions {
    package var study: (DeckID) -> Void
    package var showCards: (DeckInfo) -> Void
    /// The exam of the folder that a deck belongs to.
    package var exam: (DeckInfo) -> Date?
    package var setExam: (DeckInfo, Date) -> Void

    package init(
        study: @escaping (DeckID) -> Void = { _ in },
        showCards: @escaping (DeckInfo) -> Void = { _ in },
        exam: @escaping (DeckInfo) -> Date? = { _ in nil },
        setExam: @escaping (DeckInfo, Date) -> Void = { _, _ in }
    ) {
        self.study = study
        self.showCards = showCards
        self.exam = exam
        self.setExam = setExam
    }
}

extension EnvironmentValues {
    @Entry var libraryActions = LibraryActions()
}

/// One part of a deck, for a page that has its own switch between the parts.
package struct DeckPartView: View {
    private let deck: DeckInfo
    private let title: String?
    private let part: DeckPart

    @Environment(\.libraryActions) private var actions

    /// - Parameter title: instead of the name of the deck.
    package init(deck: DeckInfo, title: String? = nil, part: DeckPart) {
        self.deck = deck
        self.title = title
        self.part = part
    }

    package var body: some View {
        switch part {
        case .cards:
            DeckDetailView(deck: deck, title: title)
        case .timing:
            TimingView(deck: deck, exam: actions.exam(deck)) { actions.setExam(deck, $0) }
                .navigationTitle(title ?? DeckDetailView.leafName(from: deck.name))
        case .progress:
            DeckProgressView(deck: deck)
                .navigationTitle(title ?? DeckDetailView.leafName(from: deck.name))
        }
    }
}

/// The page of a deck, with the switch between its parts.
struct DeckPage: View {
    let deck: DeckInfo

    @State private var part = DeckPart.cards

    var body: some View {
        // A filtered deck only borrows cards; their times belong to the decks
        // they come from.
        if deck.isFiltered {
            DeckDetailView(deck: deck)
        } else {
            DeckPartView(deck: deck, part: part)
                .partPicker($part, options: DeckPart.allCases, title: \.title)
        }
    }
}

extension View {
    /// Subdecks open with a page of their own. Once, inside the
    /// `NavigationStack`.
    package func deckPages(_ actions: LibraryActions) -> some View {
        environment(\.libraryActions, actions)
            .navigationDestination(for: DeckInfo.self) {
                DeckPage(deck: $0).environment(\.libraryActions, actions)
            }
    }
}
