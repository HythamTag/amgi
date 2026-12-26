//
//  DeckPart.swift
//  DecksFeature
//

package import AnkiKit
package import Foundation
package import SwiftUI
import AppShared
package import Theme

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
    /// The lectures that a folder still waits for. `nil` when the deck is not
    /// the one of a folder.
    package var setLectures: (DeckInfo) -> ((ComingLectures) -> Void)?
    package var lectures: (DeckInfo) -> ComingLectures?
    package var importDeck: () -> Void
    /// The colour of the folder that a deck belongs to.
    package var tint: (DeckInfo) -> FolderTint?
    /// Free days, for the plans until an exam.
    package var days: () -> StudyDays

    package init(
        study: @escaping (DeckID) -> Void = { _ in },
        showCards: @escaping (DeckInfo) -> Void = { _ in },
        exam: @escaping (DeckInfo) -> Date? = { _ in nil },
        setExam: @escaping (DeckInfo, Date) -> Void = { _, _ in },
        lectures: @escaping (DeckInfo) -> ComingLectures? = { _ in nil },
        setLectures: @escaping (DeckInfo) -> ((ComingLectures) -> Void)? = { _ in nil },
        days: @escaping () -> StudyDays = { StudyDays() },
        tint: @escaping (DeckInfo) -> FolderTint? = { _ in nil },
        importDeck: @escaping () -> Void = {}
    ) {
        self.study = study
        self.showCards = showCards
        self.exam = exam
        self.setExam = setExam
        self.lectures = lectures
        self.setLectures = setLectures
        self.days = days
        self.importDeck = importDeck
        self.tint = tint
    }

    /// A deck without a folder gets its colour by its name, so that it is
    /// always the same one. The decks inside have the colour of the whole.
    func cover(of deck: DeckInfo) -> FolderTint {
        if let own = tint(deck) { return own }
        let whole = deck.name.prefix { $0 != ":" }
        let sum = whole.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 9973 }
        return FolderTint.covers[sum % FolderTint.covers.count]
    }
}

extension EnvironmentValues {
    @Entry package var libraryActions = LibraryActions()
}

/// The times or the progress of a deck, on a page of their own.
struct DeckPartPage: Hashable {
    let deck: DeckInfo
    /// Instead of the name of the deck.
    let title: String?
    let part: DeckPart
}

/// In the row that leads to the times of a deck: how its plan goes.
package struct TimingNote: Equatable {
    package let text: String
    package let isLate: Bool

    package init(text: String, isLate: Bool) {
        self.text = text
        self.isLate = isLate
    }
}

/// One part of a deck, for a page that has its own switch between the parts.
package struct DeckPartView: View {
    private let deck: DeckInfo
    private let title: String?
    private let part: DeckPart
    private let timing: TimingNote?

    @Environment(\.libraryActions) private var actions

    /// - Parameter title: instead of the name of the deck.
    package init(deck: DeckInfo, title: String? = nil, part: DeckPart, timing: TimingNote? = nil) {
        self.deck = deck
        self.title = title
        self.part = part
        self.timing = timing
    }

    private var name: String { title ?? deck.title }

    package var body: some View {
        switch part {
        case .cards:
            DeckDetailView(deck: deck, title: title, timing: timing)
        case .timing:
            TimingView(
                deck: deck, exam: actions.exam(deck), lectures: actions.lectures(deck), days: actions.days(),
                onExam: { actions.setExam(deck, $0) }, onLectures: actions.setLectures(deck)
            )
                .navigationTitle(L("Timing of \(name)"))
        case .progress:
            DeckProgressView(deck: deck)
                .navigationTitle(L("Progress in \(name)"))
        }
    }
}

extension View {
    /// Subdecks open with a page of their own. Once, inside the
    /// `NavigationStack`.
    package func deckPages(_ actions: LibraryActions) -> some View {
        environment(\.libraryActions, actions)
            .navigationDestination(for: DeckInfo.self) {
                DeckDetailView(deck: $0).environment(\.libraryActions, actions).sideMenuButton()
            }
            .navigationDestination(for: DeckPartPage.self) {
                DeckPartView(deck: $0.deck, title: $0.title, part: $0.part)
                    .environment(\.libraryActions, actions)
                    .sideMenuButton()
            }
    }
}
