//
//  DeckProgressModel.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation
import Theme

/// How far a deck is, and the changes to all its cards at once.
@Observable @MainActor
final class DeckProgressModel {
    struct Part: Identifiable, Equatable {
        let id: DeckID
        let name: String
        let progress: CardProgress
        /// `nil` without repeats in the last month.
        let rightPercent: Int?
    }

    /// Which cards a reset is for.
    enum Scope: Hashable {
        case all
        case missed
        case part(DeckID)
    }

    /// Cards that were missed this often are "often missed".
    static let manyMisses = 4

    let deck: DeckInfo
    private(set) var isLoaded = false
    private(set) var whole: Part?
    private(set) var minutesPerDay: Int?
    private(set) var parts: [Part] = []
    private(set) var paused = 0
    private(set) var isWorking = false
    private(set) var error: String?
    /// What was just done; it can be undone.
    private(set) var done: String?

    @ObservationIgnored private var names: [DeckID: String] = [:]
    @ObservationIgnored private var doneTask: Task<Void, Never>?
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    init(deck: DeckInfo) { self.deck = deck }

    var generation: Int { store.generation }

    // MARK: Loading

    func load() async {
        do {
            let graphs = try await statsClient.fetchGraphs(DeckSearch.term(deck.name), 30)
            whole = Self.part(deck.id, name: deck.title, graphs)
            minutesPerDay = Self.minutesPerDay(graphs.reviews)
            let counts = graphs.cardCounts
            paused = counts.includingInactive.suspended
            isLoaded = true
            let children = try await store.tree().find(deck.id)?.children.filter { !$0.isFiltered } ?? []
            var found: [Part] = []
            for child in children {
                names[child.id] = child.fullName
                let graphs = try await statsClient.fetchGraphs(DeckSearch.term(child.fullName), 30)
                try Task.checkCancellation()
                found.append(Self.part(child.id, name: child.title, graphs))
            }
            parts = found.filter { $0.progress.total > 0 }
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    static func part(_ id: DeckID, name: String, _ graphs: GraphsSnapshot) -> Part {
        Part(
            id: id, name: name, progress: CardProgress(graphs.cardCounts.includingInactive),
            rightPercent: DeckDetailStats.rightPercent(graphs)
        )
    }

    /// Over all of the last 30 days, also those without study.
    static func minutesPerDay(_ reviews: ReviewCountsAndTimes) -> Int? {
        let milliseconds = (-29...0).reduce(0) { sum, day in
            guard let time = reviews.time[day] else { return sum }
            return sum + time.learn + time.relearn + time.young + time.mature + time.filtered
        }
        return milliseconds == 0 ? nil : max(1, Int((Double(milliseconds) / 30 / 60_000).rounded()))
    }

    // MARK: Which cards

    /// Only cards that were started: the others are new already. Paused cards
    /// stay out, because the engine would bring them back.
    func search(_ scope: Scope) -> String {
        switch scope {
        case .all: "\(DeckSearch.term(deck.name)) \(started)"
        case .missed: "\(DeckSearch.term(deck.name)) \(started) prop:lapses>=\(Self.manyMisses)"
        case .part(let id): "\(DeckSearch.term(names[id] ?? deck.name)) \(started)"
        }
    }

    private var started: String { "-is:new -is:suspended" }

    func count(_ scope: Scope) async -> Int {
        (try? await cardClient.search(search(scope)).count) ?? 0
    }

    /// Repeats with a date. Cards that are still on their first times keep
    /// those: a date would take them off.
    private var repeats: String { "\(DeckSearch.term(deck.name)) is:review -is:learn -is:suspended" }
    private var late: String { "\(repeats) is:due" }

    func countRepeats() async -> Int { (try? await cardClient.search(repeats).count) ?? 0 }
    func countLate() async -> Int { (try? await cardClient.search(late).count) ?? 0 }

    // MARK: Changes

    func reset(_ scope: Scope, keepOrder: Bool, forgetMisses: Bool) async {
        // It comes first: Undo takes back the last step.
        await giveBackToday(scope)
        await change(search(scope), .forget(keepOrder: keepOrder, forgetMisses: forgetMisses)) { L("\($0) cards are new again") }
    }

    /// Cards that were begun today used up some of the new cards a day. Those
    /// that start again must not wait until tomorrow for that. Every deck
    /// counts for itself, so each one above and below gets them back.
    private func giveBackToday(_ scope: Scope) async {
        let begun = "\(search(scope)) introduced:1"
        guard !isWorking, let all = try? await cardClient.search(begun), !all.isEmpty, let decks = try? await store.tree().flattened() else { return }
        let name = if case .part(let id) = scope { names[id] ?? deck.name } else { deck.name }
        for other in decks where !other.isFiltered && ("\(other.name)::".hasPrefix("\(name)::") || "\(name)::".hasPrefix("\(other.name)::")) {
            guard let count = try? await cardClient.search("\(DeckSearch.term(other.name)) \(begun)").count, count > 0 else { continue }
            _ = try? await deckClient.customStudy(other.id, .moreNew(count))
        }
    }

    func askAllToday() async {
        await change(repeats, .setDueDate("0")) { L("\($0) cards come today") }
    }

    func spread(over days: Int) async {
        await change(late, .setDueDate("0-\(max(1, days) - 1)")) { L("\($0) cards spread out") }
    }

    func pause() async {
        await change("\(DeckSearch.term(deck.name)) -is:suspended", .suspend) { L("\($0) cards paused") }
    }

    func resume() async {
        await change("\(DeckSearch.term(deck.name)) is:suspended", .unsuspend) { L("\($0) cards are back") }
    }

    private func change(_ search: String, _ change: CardChange, _ message: (Int) -> String) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let cards = try await cardClient.search(search)
            guard !cards.isEmpty else { return }
            try await cardClient.change(change, cards)
            show(message(cards.count))
            store.apply(CollectionChanges(card: true, studyQueues: true))
        } catch {
            self.error = error.localizedDescription
        }
    }

    func undo() async {
        hideDone()
        do {
            try await cardClient.undoLast()
            store.apply(CollectionChanges(card: true, studyQueues: true))
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Long enough to read it and to change one's mind.
    private func show(_ message: String) {
        done = message
        doneTask?.cancel()
        doneTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.done = nil
        }
    }

    func hideDone() {
        doneTask?.cancel()
        done = nil
    }

    func clearError() { error = nil }
}
