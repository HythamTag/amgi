//
//  DeckForecast.swift
//  DecksFeature
//

import AnkiClients
package import AnkiKit
import AppCore
import AppShared
import Dependencies

/// How many cards of a deck come on the next days, as its times are now.
package struct DeckForecast: Equatable, Sendable {
    /// Today first. When every answer is right; cards that are missed come on
    /// top.
    package let cards: [Int]
    /// New cards that were never shown.
    package let waiting: Int
    /// The day of the last new card, counted from today; `nil` when it can't
    /// be said, because no new card comes.
    package let lastNewDay: Int?

    package init(cards: [Int], waiting: Int, lastNewDay: Int?) {
        self.cards = cards
        self.waiting = waiting
        self.lastNewDay = lastNewDay
    }

    init(_ plan: TimingPlan, waiting: Int, due: [Int: Int], days: Int, free: Set<Int>, exams: [Int]) {
        cards = TimingForecast.cardsPerDay(plan, waiting: waiting, due: due, days: days, free: free, exams: exams)
        self.waiting = waiting
        lastNewDay = TimingForecast.lastNewDay(waiting: waiting, perDay: plan.newPerDay, free: free)
    }
}

@MainActor
package struct DeckForecasts {
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.statsClient) private var statsClient

    package init() {}

    /// - Parameters:
    ///   - free: days without cards, counted from today.
    ///   - exams: days of exams, counted from today.
    package func forecast(of deck: DeckInfo, days: Int, free: Set<Int> = [], exams: [Int] = []) async throws -> DeckForecast {
        let context = try await deckClient.fetchDeckConfigContext(deck.id)
        let options = try await deckClient.getDeckConfig(deck.id).applying(context.currentDeck?.limits)
        let graphs = try await statsClient.fetchGraphs(DeckSearch.term(deck.name), 1)
        return DeckForecast(
            TimingPlan(options.config), waiting: graphs.cardCounts.excludingInactive.newCards,
            due: graphs.futureDue.futureDue, days: days, free: free, exams: exams
        )
    }
}
