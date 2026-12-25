//
//  CatchUp.swift
//  DecksFeature
//

import AnkiClients
package import AnkiKit
import AppShared
import Dependencies

/// After some days without study: cards wait from all of them. They can come
/// a few at a time instead of all today.
@MainActor
package struct CatchUp {
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.collectionStore) private var store

    package init() {}

    private static let waiting = "prop:due<0 is:review -is:learn -is:suspended -deck:filtered"
    /// The engine knows how likely someone still remembers a card, but only
    /// when it learns from the answers.
    private static let remembered = ["0.5", "0.6", "0.7", "0.8", "0.9", "1"]
    /// Otherwise: a few days late are worse for a card that comes often.
    private static let intervals = [4, 8, 15, 31]

    /// The cards that should have come before today; those that will be
    /// forgotten first come first.
    /// - Parameter deck: only those in this deck.
    package func cards(of deck: DeckInfo? = nil) async throws -> [CardID] {
        let waiting = [deck.map { DeckSearch.term($0.name) }, Self.waiting].compactMap(\.self).joined(separator: " ")
        let all = try await cardClient.search(waiting)
        guard all.count > 1 else { return all }
        var result: [CardID] = [], taken: Set<CardID> = []
        for part in Self.remembered.map({ "prop:r<\($0)" }) + Self.intervals.map({ "prop:ivl<\($0)" }) {
            for card in try await cardClient.search("\(waiting) \(part)") where taken.insert(card).inserted { result.append(card) }
            if result.count >= all.count { break }
        }
        return result + all.filter { !taken.contains($0) }
    }

    /// The days on which they come, counted from today, each with its cards.
    /// - Parameter free: days that stay without cards.
    nonisolated static func parts(_ cards: [CardID], days: Int, free: Set<Int> = []) -> [(day: Int, cards: [CardID])] {
        guard days > 0, !cards.isEmpty else { return [] }
        let each = (cards.count + days - 1) / days
        var day = 0
        return stride(from: 0, to: cards.count, by: each).map { start in
            while free.contains(day), day > 0 { day += 1 }
            defer { day += 1 }
            return (day, Array(cards[start..<min(start + each, cards.count)]))
        }
    }

    /// The last day of it, counted from today.
    package nonisolated static func lastDay(count: Int, days: Int, free: Set<Int> = []) -> Int {
        parts(Array(repeating: CardID(0), count: count), days: days, free: free).last?.day ?? 0
    }

    /// - Returns: how many steps "Undo" has to take back.
    package func spread(_ cards: [CardID], over days: Int, free: Set<Int> = []) async throws -> Int {
        var steps = 0
        defer { if steps > 0 { store.apply(CollectionChanges(card: true, studyQueues: true)) } }
        // Those of today are due already.
        for part in Self.parts(cards, days: days, free: free) where part.day > 0 {
            try await cardClient.change(.setDueDate(String(part.day)), part.cards)
            steps += 1
        }
        return steps
    }

    package func undo(_ steps: Int) async throws {
        for _ in 0..<steps { try await cardClient.undoLast() }
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }
}
