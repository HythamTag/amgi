//
//  HomeModel.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import DecksFeature
import Dependencies
import Foundation
import Observation

/// What is due today, by folder, and how far each folder is.
@Observable @MainActor
final class HomeModel {
    private(set) var hasLoaded = false
    private(set) var error: String?
    private(set) var due: [HomeNumbers.Due] = []
    private(set) var dueByFolder: [Subject.ID: Int] = [:]
    private(set) var hasDeck: Set<Subject.ID> = []
    private(set) var minutes: Int?
    private(set) var progress: [Subject.ID: CardProgress] = [:]
    /// "100 cards by 9 February", for folders whose deck has such a goal.
    private(set) var goals: [Subject.ID: GoalOutlook] = [:]
    /// `nil` when nothing special waits.
    private(set) var away: WelcomeBack.Away?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private let forecasts = DeckForecasts()

    /// Fewer cards than that are no wall.
    private static let manyCards = 30

    private func lookAtWaiting(_ days: Int) async {
        guard days >= 2, cards >= Self.manyCards else { return away = nil }
        let waiting = (try? await CatchUp().cards().count) ?? 0
        guard !Task.isCancelled else { return }
        away = waiting >= Self.manyCards ? .init(days: days, cards: waiting) : nil
    }

    var generation: Int { store.generation }
    var cards: Int { due.reduce(0) { $0 + $1.cards } }

    /// The numbers of today come first; the rest needs a look at every card.
    /// - Parameter free: days without cards, counted from today.
    func load(folders: [Subject], settings: [Subject.ID: SubjectSettings], free: Set<Int> = []) async {
        let tree: [DeckTreeNode]
        do {
            tree = try await store.tree()
            error = nil
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            hasLoaded = true
            return
        }
        let decks: [(folder: Subject, deck: DeckTreeNode)] = folders.compactMap { folder in
            settings[folder.id].flatMap { HomeNumbers.deck(of: $0, in: tree) }.map { (folder, $0) }
        }
        hasDeck = Set(decks.map(\.folder.id))
        goals = goals.filter { hasDeck.contains($0.key) }
        dueByFolder = Dictionary(decks.map { ($0.folder.id, $0.deck.counts.total) }, uniquingKeysWith: max)
        due = HomeNumbers.due(
            folders: decks.map { (id: $0.folder.id, name: $0.folder.name, exam: settings[$0.folder.id]?.examDate, deck: $0.deck) },
            in: tree
        )
        hasLoaded = true

        if let graphs = try? await statsClient.fetchGraphs("", 30), !Task.isCancelled {
            minutes = HomeNumbers.minutes(for: cards, reviews: graphs.reviews)
            await lookAtWaiting(HomeNumbers.daysAway(graphs.reviews))
        }
        for (folder, deck) in decks {
            guard let graphs = try? await statsClient.fetchGraphs(DeckSearch.term(deck.fullName), 1),
                  !Task.isCancelled else { continue }
            progress[folder.id] = CardProgress(graphs.cardCounts.includingInactive)
            let goal = (try? await forecasts.goal(of: deck.asDeckInfo, free: free)).flatMap(\.self)
            if !Task.isCancelled { goals[folder.id] = goal }
        }
    }
}
