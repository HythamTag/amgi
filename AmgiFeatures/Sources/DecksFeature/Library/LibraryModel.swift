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
    /// Set when a deck could not be deleted.
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    var generation: Int { store.generation }

    // MARK: - Loading

    func load() async {
        await AppSignpost.measure("LibraryLoad") { await loadDecks() }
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
        for deck in decks {
            if let hit = deck.find(id) { return hit }
        }
        return nil
    }

    func matches(_ text: String) -> [DeckTreeNode] {
        func search(_ nodes: [DeckTreeNode]) -> [DeckTreeNode] {
            nodes.flatMap { node in
                (node.fullName.localizedStandardContains(text) ? [node] : []) + search(node.children)
            }
        }
        return search(decks)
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
