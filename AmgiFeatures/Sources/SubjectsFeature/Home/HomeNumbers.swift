//
//  HomeNumbers.swift
//  SubjectsFeature
//

import AnkiKit
import Foundation

/// What Home and the folders count. No views and no database, so that every
/// number can be tested.
enum HomeNumbers {
    /// The deck of a folder. After a new import it can have another id, but
    /// it still has its name.
    static func deck(of settings: SubjectSettings, in tree: [DeckTreeNode]) -> DeckTreeNode? {
        if let id = settings.deckID, let deck = tree.find(DeckID(id)) { return deck }
        guard let name = settings.deckName else { return nil }
        return tree.flattened().first { $0.name == name }.flatMap { tree.find($0.id) }
    }

    /// Something to study today: a folder, or a deck that is in none.
    struct Due: Identifiable, Equatable, Sendable {
        let id: DeckID
        let name: String
        let cards: Int
        /// The folder it belongs to.
        let folder: String?
    }

    /// Folders by exam, then decks without a folder. No card counts twice.
    ///
    /// A deck inside the deck of another folder is part of that one. A deck
    /// that only holds decks of folders is not offered itself, but the other
    /// decks in it are. Cards that lie directly in such a deck are left out:
    /// they can't be studied without the decks below.
    static func due(
        folders: [(id: String, name: String, exam: Date?, deck: DeckTreeNode)], in tree: [DeckTreeNode], now: Date = .now
    ) -> [Due] {
        let all = Set(folders.map(\.deck.id))
        let inside = Set(folders.flatMap { $0.deck.flattened().map(\.id) })
        var taken: Set<DeckID> = []
        var result: [Due] = []
        for folder in folders.sorted(by: { order($0.exam, before: $1.exam, now: now) })
        where !inside.contains(folder.deck.id) && taken.insert(folder.deck.id).inserted {
            result.append(Due(id: folder.deck.id, name: folder.name, cards: folder.deck.counts.total, folder: folder.id))
        }
        var rest: [DeckTreeNode] = []
        func addRest(_ nodes: [DeckTreeNode]) {
            for node in nodes where !all.contains(node.id) {
                if node.flattened().contains(where: { all.contains($0.id) }) {
                    addRest(node.children)
                } else {
                    rest.append(node)
                }
            }
        }
        addRest(tree)
        result += opened(rest).map { Due(id: $0.id, name: $0.name, cards: $0.counts.total, folder: nil) }
        return result.filter { $0.cards > 0 }
    }

    /// A single deck that only holds other decks says nothing about what to
    /// study, so the decks inside take its place.
    private static func opened(_ decks: [DeckTreeNode]) -> [DeckTreeNode] {
        var level = decks.filter { $0.counts.total > 0 }
        while level.count == 1, let only = level.first {
            let inside = only.children.filter { $0.counts.total > 0 }
            // Fewer inside means that it has cards of its own.
            guard inside.count > 1, inside.reduce(0, { $0 + $1.counts.total }) >= only.counts.total else { break }
            level = inside
        }
        return level
    }

    /// About how many minutes `cards` take, from the last 30 days. `nil`
    /// when there are too few answers to say.
    static func minutes(for cards: Int, reviews: ReviewCountsAndTimes) -> Int? {
        let days = -29...0
        let answers = days.reduce(0) { $0 + (reviews.count[$1].map(total) ?? 0) }
        let milliseconds = days.reduce(0) { $0 + (reviews.time[$1].map(total) ?? 0) }
        guard cards > 0, answers >= 20, milliseconds > 0 else { return nil }
        return max(1, Int((Double(cards) * Double(milliseconds) / Double(answers) / 60_000).rounded()))
    }

    private static func total(_ day: ReviewCountsAndTimes.Reviews) -> Int {
        day.learn + day.relearn + day.young + day.mature + day.filtered
    }

    /// Whole days as people count them: tomorrow is 1, however late it is.
    static func days(until exam: Date, from now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: exam)).day ?? 0
    }

    /// The nearest exam first, then folders without one; past exams last.
    static func order(_ a: Date?, before b: Date?, now: Date = .now) -> Bool {
        func rank(_ date: Date?) -> (Int, TimeInterval) {
            guard let date else { return (1, 0) }
            let left = date.timeIntervalSince(now)
            return left < 0 ? (2, -left) : (0, left)
        }
        return rank(a) < rank(b)
    }
}

/// How far the cards of a folder are.
struct FolderProgress: Equatable, Sendable {
    var known = 0
    var learning = 0
    var total = 0

    init(known: Int = 0, learning: Int = 0, total: Int = 0) {
        self.known = known
        self.learning = learning
        self.total = total
    }

    init(_ counts: CardCountsSeries.Counts) {
        known = counts.mature
        learning = counts.young + counts.learn + counts.relearn
        total = counts.total
    }
}
