//
//  FoundShelf.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme

/// A folder or a deck whose name someone looked for.
enum FoundShelf: Identifiable, Equatable {
    case folder(Subject)
    case deck(DeckInfo)

    enum ID: Hashable {
        case folder(Subject.ID), deck(DeckID)
    }

    var id: ID {
        switch self {
        case .folder(let folder): .folder(folder.id)
        case .deck(let deck): .deck(deck.id)
        }
    }
}

extension SearchQuery {
    /// Folders first. "robotics exam" finds the deck "Exam" inside "Robotics",
    /// but "robotics" alone not everything that is in there.
    func shelves(folders: [Subject], decks: [DeckInfo]) -> [FoundShelf] {
        let single = words.compactMap { SearchQuery($0) }
        let found = decks.compactMap { deck -> (deck: DeckInfo, isWhole: Bool, depth: Int)? in
            let title = SearchText(deck.title), isWhole = score(title) != nil
            let isInside = score(SearchText(DeckInfo.path(of: deck.name))) != nil && single.contains { $0.score(title) != nil }
            guard isWhole || isInside else { return nil }
            return (deck, isWhole, deck.name.components(separatedBy: "::").count)
        }
        let sorted = found.sorted { one, other in
            if one.isWhole != other.isWhole { return one.isWhole }
            if one.depth != other.depth { return one.depth < other.depth }
            let order = one.deck.title.localizedStandardCompare(other.deck.title)
            return order == .orderedSame ? one.deck.name < other.deck.name : order == .orderedAscending
        }
        return folders.filter { score(SearchText($0.name)) != nil }.map(FoundShelf.folder) + sorted.map { .deck($0.deck) }
    }
}

struct FoundShelfRow: View {
    let shelf: FoundShelf
    let query: SearchQuery
    let tint: (Subject) -> FolderTint

    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            switch shelf {
            case .folder(let folder): FolderMark(tint: tint(folder))
            case .deck: Image(systemName: "rectangle.stack").foregroundStyle(palette.accent)
            }
        }
        .frame(width: 28)
        .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            FoundWordsText(text: title, query: query)
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            Text(place)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .lineLimit(1)
    }

    private var title: String {
        switch shelf {
        case .folder(let folder): folder.name
        case .deck(let deck): deck.title
        }
    }

    private var place: String {
        switch shelf {
        case .folder: return L("Folder")
        case .deck(let deck):
            let above = deck.name.components(separatedBy: "::").dropLast().joined(separator: "::")
            return above.isEmpty ? L("Deck") : L("Deck in \(DeckInfo.path(of: above))")
        }
    }
}
