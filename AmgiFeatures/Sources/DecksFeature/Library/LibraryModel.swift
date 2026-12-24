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
import UI

/// The deck tree with its due counts, and the review activity of the last year.
@Observable
@MainActor
final class LibraryModel {
    enum Phase: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    struct Activity: Equatable {
        let streak: Int
        let heatmap: HeatmapCardData
    }

    private(set) var phase: Phase = .loading
    private(set) var decks: [DeckTreeNode] = []
    private(set) var activity: Activity?
    /// Set when a deck could not be deleted.
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    var generation: Int { store.generation }

    // MARK: - Loading

    /// The decks come first: they are what the screen is for, and the activity
    /// needs a scan of a year of reviews.
    func load() async {
        await AppSignpost.measure("LibraryLoad") { await loadDecksAndActivity() }
    }

    private func loadDecksAndActivity() async {
        do {
            decks = try await store.tree()
            phase = .loaded
        } catch is CancellationError {
            return
        } catch {
            Log.decks.error("Error loading decks: \(error)")
            phase = .failed(error.localizedDescription)
            return
        }
        await loadActivity()
    }

    private func loadActivity() async {
        let days = 365
        guard !decks.isEmpty, let graphs = try? await statsClient.fetchGraphs("", days),
              !Task.isCancelled else { return }
        let reviews = graphs.reviews.count
        activity = Activity(
            streak: StreakCalculator.streak(reviews: reviews, window: days),
            heatmap: Self.heatmap(reviews: reviews)
        )
    }

    static func heatmap(reviews: [Int: ReviewCountsAndTimes.Reviews]) -> HeatmapCardData {
        var counts = [Int: Int](minimumCapacity: min(reviews.count, 365))
        for (offset, day) in reviews where (-364...0).contains(offset) {
            let total = day.learn + day.relearn + day.young + day.mature + day.filtered
            if total > 0 { counts[offset] = total }
        }
        return HeatmapCardData(counts: counts, maxCount: max(1, counts.values.max() ?? 1))
    }

    // MARK: - Decks

    func deck(_ id: DeckID) -> DeckTreeNode? {
        for deck in decks {
            if let hit = deck.find(id) { return hit }
        }
        return nil
    }

    /// Everything due today. A deck's counts already include its subdecks.
    var due: DeckCounts {
        decks.reduce(into: .zero) {
            $0.newCount += $1.counts.newCount
            $0.learnCount += $1.counts.learnCount
            $0.reviewCount += $1.counts.reviewCount
        }
    }

    /// The decks to offer for study. A single deck that only holds other decks
    /// says nothing about what to study, so its subdecks take its place.
    var dueDecks: [DeckTreeNode] {
        var level = decks.filter { $0.counts.total > 0 }
        while level.count == 1, let only = level.first {
            let inside = only.children.filter { $0.counts.total > 0 }
            guard inside.count > 1 else { break }
            level = inside
        }
        return level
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
