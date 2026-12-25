//
//  StudyWeek.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies

/// The days of the week for all decks at once. The engine keeps them in the
/// options of each deck.
@MainActor
package struct StudyWeek {
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var store

    package init() {}

    /// `nil` when the decks don't agree.
    package func load() async throws -> [DayLoad]? {
        guard let first = try await store.tree().flattened().first(where: { !$0.isFiltered }) else { return nil }
        let used = try await deckClient.fetchDeckConfigContext(first.id).allConfig.filter { $0.useCount > 0 }
        let weeks = Set(used.map { TimingPlan($0.config.config).days })
        return weeks.count == 1 ? weeks.first : nil
    }

    package func save(_ week: [DayLoad]) async throws {
        var seen: Set<DeckConfigID> = []
        for deck in try await store.tree().flattened() where !deck.isFiltered {
            let shared = try await deckClient.getDeckConfig(deck.id)
            guard seen.insert(shared.id).inserted else { continue }
            let context = try await deckClient.fetchDeckConfigContext(deck.id)
            var options = shared.applying(context.currentDeck?.limits)
            var plan = TimingPlan(options.config)
            guard plan.days != week else { continue }
            plan.days = week
            options.config = plan.applied(to: options.config)
            try await deckClient.updateDeckConfig(
                deck.id, options, false, context.fsrs,
                context.newCardsIgnoreReviewLimit, context.applyAllParentLimits, context.fsrsHealthCheck
            )
        }
        store.apply(CollectionChanges(deck: true, studyQueues: true))
    }
}
