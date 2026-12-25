//
//  HomeNumbers.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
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

    typealias FolderDeck = (id: String, name: String, exam: Date?, deck: DeckTreeNode)

    /// Folders by exam, and the decks without a folder. No card counts twice.
    ///
    /// A deck inside the deck of another folder is part of that one. A deck
    /// that only holds decks of folders is not offered itself, but the other
    /// decks in it are. Cards that lie directly in such a deck are left out:
    /// they can't be studied without the decks below.
    static func parts(
        folders: [FolderDeck], in tree: [DeckTreeNode], now: Date = .now
    ) -> (folders: [FolderDeck], rest: [DeckTreeNode]) {
        let all = Set(folders.map(\.deck.id))
        let inside = Set(folders.flatMap { $0.deck.flattened().map(\.id) })
        var taken: Set<DeckID> = []
        let own = folders.sorted { order($0.exam, before: $1.exam, now: now) }.filter {
            !inside.contains($0.deck.id) && taken.insert($0.deck.id).inserted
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
        return (own, rest)
    }

    /// What there is to study today.
    static func due(folders: [FolderDeck], in tree: [DeckTreeNode], now: Date = .now) -> [Due] {
        let parts = parts(folders: folders, in: tree, now: now)
        let own = parts.folders.map { Due(id: $0.deck.id, name: $0.name, cards: $0.deck.counts.total, folder: $0.id) }
        let rest = opened(parts.rest).map { Due(id: $0.id, name: $0.name, cards: $0.counts.total, folder: nil) }
        return (own + rest).filter { $0.cards > 0 }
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
        guard cards > 0, let seconds = secondsPerCard(reviews) else { return nil }
        return max(1, Int((Double(cards) * seconds / 60).rounded()))
    }

    static func secondsPerCard(_ reviews: ReviewCountsAndTimes) -> Double? {
        let days = -29...0
        let answers = days.reduce(0) { $0 + (reviews.count[$1].map(total) ?? 0) }
        let milliseconds = days.reduce(0) { $0 + (reviews.time[$1].map(total) ?? 0) }
        guard answers >= 20, milliseconds > 0 else { return nil }
        return Double(milliseconds) / Double(answers) / 1000
    }

    /// The days before today without any answer. At most 30: earlier ones are
    /// not in the numbers.
    static func daysAway(_ reviews: ReviewCountsAndTimes) -> Int {
        (1...29).prefix { (reviews.count[-$0].map(total) ?? 0) == 0 }.count
    }

    private static func total(_ day: ReviewCountsAndTimes.Reviews) -> Int {
        day.learn + day.relearn + day.young + day.mature + day.filtered
    }

    /// Whole days as people count them: tomorrow is 1, however late it is.
    static func days(until exam: Date, from now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.days(from: now, to: exam)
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
