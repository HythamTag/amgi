//
//  LibraryModel.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import OSLog

/// The deck tree with its due counts.
@Observable
@MainActor
final class LibraryModel {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    private(set) var decks: [DeckTreeNode] = []
    /// How long the cards of today take.
    private(set) var minutes: Int?
    /// Set when a deck could not be deleted.
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    var generation: Int { store.generation }

    var cards: Int { decks.reduce(0) { $0 + $1.counts.total } }

    /// Those with cards for today, the one with the nearest exam first.
    func due(exam: (DeckInfo) -> Date?, now: Date = .now) -> [DeckTreeNode] {
        let waiting = decks.filter { $0.counts.total > 0 }.map { deck in
            (deck, exam(deck.asDeckInfo).flatMap { $0 > now ? $0 : nil } ?? .distantFuture)
        }
        // Without an exam they keep their order.
        return waiting.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }.map(\.element.0)
    }

    // MARK: - Loading

    func load() async {
        await AppSignpost.measure("LibraryLoad") { await loadDecks() }
        guard cards > 0, let graphs = try? await statsClient.fetchGraphs("", 30), !Task.isCancelled else { return }
        minutes = CardTime.minutes(for: cards, reviews: graphs.reviews)
    }

    private func loadDecks() async {
        do {
            decks = try await store.tree()
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            Log.decks.error("Error loading decks: \(error)")
            phase = .failed(error.localizedDescription)
        }
    }

    // MARK: - Decks

    func deck(_ id: DeckID) -> DeckTreeNode? {
        decks.find(id)
    }

    func delete(_ id: DeckID) async {
        do {
            store.apply(try await deckClient.delete(id))
        } catch {
            Log.decks.error("Delete failed: \(error)")
            errorMessage = error.localizedDescription
        }
    }
}
