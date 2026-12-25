//
//  TimingModel.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation

/// The plan of one deck, and who else it belongs to.
///
/// Decks can share their options. A plan for this deck only must not change
/// the others, so a shared deck gets options of its own when it is saved.
@Observable @MainActor
final class TimingModel {
    let deck: DeckInfo
    /// Counted from today.
    let freeDays: Set<Int>
    /// The plan until the exam keeps room for them.
    var lectures: ComingLectures?

    var plan = TimingPlan()
    /// Also for all decks inside this one.
    var includesSubdecks = false
    /// The engine plans by memory (FSRS), or by a fixed rule. One switch for
    /// all decks.
    var usesMemory = true

    private(set) var isLoaded = false
    private(set) var isSaving = false
    private(set) var error: String?
    private(set) var subdecks: [DeckID] = []
    /// New cards that were never shown.
    private(set) var waiting = 0
    private(set) var due: [Int: Int] = [:]
    /// Every card, also those seen already.
    private(set) var total = 0
    private(set) var usedMemory = true

    @ObservationIgnored private var saved = TimingPlan()
    @ObservationIgnored private var options: DeckConfig?
    @ObservationIgnored private var context = DeckConfigsForUpdate()
    @ObservationIgnored private var optionsOfDecks: [DeckID: DeckConfigID] = [:]

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    init(deck: DeckInfo, days: StudyDays = StudyDays(), lectures: ComingLectures? = nil) {
        self.deck = deck
        self.lectures = lectures
        freeDays = days.freeOffsets()
    }

    var generation: Int { store.generation }

    private var subdecksFollow: Bool {
        guard let id = options?.id else { return true }
        return subdecks.allSatisfy { optionsOfDecks[$0] == id }
    }

    var hasChanges: Bool {
        isLoaded && (plan != saved || usesMemory != usedMemory || (includesSubdecks && !subdecksFollow))
    }

    // MARK: Loading

    /// What is being changed here stays; only the numbers around it are new.
    func load() async {
        let keepsPlan = hasChanges
        do {
            let options = try await deckClient.getDeckConfig(deck.id)
            context = try await deckClient.fetchDeckConfigContext(deck.id)
            subdecks = try await store.tree().find(deck.id)?.flattened().filter { !$0.isFiltered }.map(\.id) ?? []
            var found: [DeckID: DeckConfigID] = [deck.id: options.id]
            for id in subdecks { found[id] = try await deckClient.getDeckConfig(id).id }
            optionsOfDecks = found
            self.options = options.applying(context.currentDeck?.limits)
            saved = self.options.map { TimingPlan($0.config) } ?? TimingPlan()
            usedMemory = context.fsrs
            let draft = Self.drafts.removeValue(forKey: draftKey)
            if !keepsPlan {
                plan = draft?.plan ?? saved
                usesMemory = draft?.usesMemory ?? usedMemory
                includesSubdecks = draft?.includesSubdecks ?? (!subdecks.isEmpty && subdecksFollow)
            }
            error = nil
            isLoaded = true
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            return
        }
        if let graphs = try? await statsClient.fetchGraphs(DeckSearch.term(deck.name), 1), !Task.isCancelled {
            waiting = graphs.cardCounts.excludingInactive.newCards
            due = graphs.futureDue.futureDue
            total = graphs.cardCounts.total
        }
    }

    // MARK: Leaving

    /// What was changed but not saved, for when the page is opened again.
    private struct Draft {
        let plan: TimingPlan
        let usesMemory: Bool
        let includesSubdecks: Bool
    }

    private struct DraftKey: Hashable {
        let profile: String
        let deck: DeckID
    }

    private static var drafts: [DraftKey: Draft] = [:]
    private var draftKey: DraftKey { DraftKey(profile: ProfileScope.current(), deck: deck.id) }

    func leave() {
        guard hasChanges else { return }
        Self.drafts[draftKey] = Draft(plan: plan, usesMemory: usesMemory, includesSubdecks: includesSubdecks)
    }

    /// "Show All Options" has changed them.
    func optionsChanged() { store.apply(CollectionChanges(deck: true, studyQueues: true)) }

    func discard() {
        plan = saved
        usesMemory = usedMemory
        includesSubdecks = !subdecks.isEmpty && subdecksFollow
    }

    // MARK: The exam

    var way: TimingForecast.Way? { way(to: plan.exam, lectures: lectures) }

    func way(to exam: Date?, lectures: ComingLectures?) -> TimingForecast.Way? {
        exam.flatMap {
            TimingForecast.way(
                to: $0, quietDays: plan.quietDays, waiting: waiting, total: total, lectures: lectures, free: freeDays
            )
        }
    }

    func choose(_ kind: TimingPlan.Kind, exam: Date?) {
        plan.kind = kind
        guard kind == .exam else { return }
        let future = [exam, plan.exam].compactMap(\.self).first { $0 > .now }
        plan.exam = future ?? Calendar.current.date(byAdding: .day, value: 56, to: .now)
    }

    // MARK: Saving

    /// Whether it worked; if not, `error` says why.
    func save() async -> Bool {
        guard var new = options, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        var plan = plan
        if plan.kind == .exam, let way { plan.newPerDay = way.newPerDay }
        new.config = plan.applied(to: new.config)
        do {
            if isSharedOutside {
                try await deckClient.createDeckPreset(deck.id, new, freeName, includesSubdecks)
                let own = try await deckClient.getDeckConfig(deck.id)
                new.id = own.id
                new.name = own.name
                // Making the copy leaves the numbers of the deck itself and
                // the switch for all decks alone.
                if usesMemory != usedMemory || hasOwnLimits { try await update(new) }
            } else {
                try await update(new)
            }
            self.plan = plan
            saved = plan
            usedMemory = usesMemory
            error = nil
            store.apply(CollectionChanges(deck: true, studyQueues: true))
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func update(_ options: DeckConfig) async throws {
        try await deckClient.updateDeckConfig(
            deck.id, options, includesSubdecks, usesMemory,
            context.newCardsIgnoreReviewLimit, context.applyAllParentLimits, context.fsrsHealthCheck
        )
    }

    /// Decks that this plan is not for use the same options.
    private var isSharedOutside: Bool {
        guard let id = options?.id else { return false }
        let users = context.allConfig.first { $0.config.id == id }?.useCount ?? 0
        let here = [deck.id] + (includesSubdecks ? subdecks : [])
        return users > here.count { optionsOfDecks[$0] == id }
    }

    private var hasOwnLimits: Bool {
        guard let limits = context.currentDeck?.limits else { return false }
        return limits.new != nil || limits.review != nil || limits.desiredRetention != nil
    }

    private var freeName: String {
        let base = deck.title
        let taken = Set(context.allConfig.map { $0.config.name.lowercased() })
        let names = [base] + (2...(taken.count + 2)).map { "\(base) \($0)" }
        return names.first { !taken.contains($0.lowercased()) } ?? base
    }
}
