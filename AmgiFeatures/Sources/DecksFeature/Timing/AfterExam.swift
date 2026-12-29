//
//  AfterExam.swift
//  DecksFeature
//

import AnkiClients
package import AnkiKit
import AppShared
import Dependencies
package import Foundation

/// What can happen with a deck around its exam.
@MainActor
package struct AfterExam {
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.collectionStore) private var store

    package init() {}

    // MARK: The day before

    package nonisolated static let lastLook = 40

    /// The cards that were missed most in the last month, the shakiest first.
    /// Nothing new: that would only make someone nervous.
    package func weakest(of deck: DeckInfo, limit: Int = lastLook) async throws -> [CardID] {
        let weak = "\(DeckSearch.term(deck.name)) (rated:30:1 or prop:lapses>2) -is:new -is:suspended"
        let all = try await cardClient.search(weak)
        guard all.count > limit else { return all }
        var result: [CardID] = [], taken: Set<CardID> = []
        for chance in ["0.7", "0.8", "0.9"] where result.count < limit {
            for card in try await cardClient.search("\(weak) prop:r<\(chance)") where taken.insert(card).inserted { result.append(card) }
        }
        return Array((result + all.filter { !taken.contains($0) }).prefix(limit))
    }

    // MARK: After it

    /// No card of this deck comes any more, on no device.
    /// - Returns: the cards that were still coming. Those that were paused
    ///   before are not among them, so they stay paused later.
    package func putAway(_ deck: DeckInfo) async throws -> [CardID] {
        let cards = try await cardClient.search("\(DeckSearch.term(deck.name)) -is:suspended")
        guard !cards.isEmpty else { return [] }
        try await cardClient.change(.suspend, cards)
        store.apply(CollectionChanges(card: true, studyQueues: true))
        return cards
    }

    /// Takes back `putAway`, right after it.
    package func undoPutAway() async throws {
        try await cardClient.undoLast()
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }

    /// The cards come back with their dates. Those that waited in the
    /// meantime come a few at a time.
    /// - Parameter cards: what `putAway` gave; without them all come back.
    package func bringBack(_ cards: [CardID], of deck: DeckInfo, free: Set<Int> = []) async throws {
        let paused = try await cardClient.search("\(DeckSearch.term(deck.name)) is:suspended")
        let known = Set(cards)
        let back = known.isEmpty ? paused : paused.filter(known.contains)
        guard !back.isEmpty else { return }
        try await cardClient.change(.unsuspend, back)
        store.apply(CollectionChanges(card: true, studyQueues: true))
        let waiting = try await CatchUp().cards(of: deck)
        _ = try await CatchUp().spread(waiting, over: Self.days(for: waiting.count), free: free)
    }

    /// About thirty more cards on a day.
    nonisolated static func days(for cards: Int) -> Int { max(1, (cards + 29) / 30) }

    /// How many cards come at most on a day to keep a subject fresh.
    package nonisolated static let freshCards = 5

    /// A few cards a day, nothing new.
    package func keepFresh(_ deck: DeckInfo) async throws {
        try await save(deck) {
            $0.kind = .automatic
            $0.newPerDay = 0
            $0.repeatsPerDay = Self.freshCards
            $0.sureness = 80
        }
        let waiting = try await CatchUp().cards(of: deck)
        _ = try await CatchUp().spread(waiting, over: max(1, (waiting.count + Self.freshCards - 1) / Self.freshCards))
    }

    /// The plan starts with what is known now.
    package func learnAgain(_ deck: DeckInfo, until exam: Date) async throws {
        try await save(deck) {
            $0.kind = .exam
            $0.exam = exam
            $0.repeatsPerDay = max($0.repeatsPerDay, TimingPlan().repeatsPerDay)
        }
    }

    private struct NotSaved: LocalizedError {
        let errorDescription: String?
    }

    private func save(_ deck: DeckInfo, _ change: (inout TimingPlan) -> Void) async throws {
        let model = TimingModel(deck: deck)
        await model.load()
        guard model.isLoaded else { throw NotSaved(errorDescription: model.error) }
        var plan = model.plan
        change(&plan)
        model.plan = plan
        guard model.hasChanges else { return }
        guard await model.save() else { throw NotSaved(errorDescription: model.error) }
    }
}
