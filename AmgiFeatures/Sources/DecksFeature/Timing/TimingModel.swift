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
import Theme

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
    /// Cards that were seen at least once.
    private(set) var started = 0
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
        isLoaded && (plan != saved || fit != nil || usesMemory != usedMemory || (includesSubdecks && !subdecksFollow))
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
            let draft = Self.drafts.all.removeValue(forKey: draftKey)
            if !keepsPlan {
                plan = draft?.plan ?? saved
                usesMemory = draft?.usesMemory ?? usedMemory
                fit = draft?.fit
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
            started = graphs.cardCounts.started
            remembered = Self.remembered(graphs.trueRetention.year)
        }
    }

    static func remembered(_ year: TrueRetentionStats.TrueRetention) -> Int? {
        let right = year.youngPassed + year.maturePassed, all = right + year.youngFailed + year.matureFailed
        return all >= 50 ? Int((Double(right) / Double(all) * 100).rounded()) : nil
    }

    // MARK: Leaving

    /// What was changed but not saved, for when the page is opened again.
    fileprivate struct Draft {
        let plan: TimingPlan
        let usesMemory: Bool
        let includesSubdecks: Bool
        let fit: Fit?
    }

    fileprivate struct DraftKey: Hashable {
        let profile: String
        let deck: DeckID
    }

    /// The page of the deck says it as long as something waits here.
    @MainActor @Observable
    fileprivate final class Drafts {
        var all: [DraftKey: Draft] = [:]
    }

    private static let drafts = Drafts()
    private var draftKey: DraftKey { DraftKey(profile: ProfileScope.current(), deck: deck.id) }

    /// Whether someone changed the times of a deck and left without saving.
    static func hasDraft(of deck: DeckID) -> Bool {
        drafts.all[DraftKey(profile: ProfileScope.current(), deck: deck)] != nil
    }

    func leave() {
        guard hasChanges else { return }
        Self.drafts.all[draftKey] = Draft(plan: plan, usesMemory: usesMemory, includesSubdecks: includesSubdecks, fit: fit)
    }

    /// "Show All Options" has changed them.
    func optionsChanged() { store.apply(CollectionChanges(deck: true, studyQueues: true)) }

    func discard() {
        plan = saved
        usesMemory = usedMemory
        includesSubdecks = !subdecks.isEmpty && subdecksFollow
        fit = nil
    }

    // MARK: My memory

    /// What the engine found in the answers.
    struct Fit: Equatable {
        let weights: FsrsWeights
        /// The answers it looked at.
        let answers: Int
    }

    private(set) var isFitting = false
    /// Goes to the options with the plan.
    private(set) var fit: Fit?
    /// How many of 100 cards were right in the last year. `nil` when there
    /// are too few answers to say.
    private(set) var remembered: Int?

    /// Finds the times that fit the answers so far. Nothing changes until the
    /// plan is saved.
    func fitToAnswers() async {
        guard let options, !isFitting else { return }
        isFitting = true
        defer { isFitting = false }
        let config = options.config, name = options.name.replacingOccurrences(of: "\"", with: "\\\"")
        let search = config.paramSearch.isEmpty ? "preset:\"\(name)\" -is:suspended" : config.paramSearch
        let known = [config.fsrsParams6, config.fsrsParams5, config.fsrsParams4].first { !$0.isEmpty } ?? []
        do {
            let result = try await deckClient.computeFsrsParams(FsrsOptimizeRequest(
                search: search, currentWeights: FsrsWeights(known),
                relearningStepsPerDay: config.relearnSteps.count { $0 < Float(TimeStep.Unit.days.rawValue) }, runHealthCheck: false
            ))
            guard !Task.isCancelled else { return }
            // With too few answers the engine gives back what it was given, or
            // nearly that. Neither says anything about this person.
            guard !result.weights.isEmpty, result.trainingItemCount >= Self.enoughAnswers else {
                return error = L("There are too few answers yet. Try again in a few weeks.")
            }
            let isNew = !Self.isSame(result.weights.values, known)
            fit = isNew ? Fit(weights: result.weights, answers: result.trainingItemCount) : nil
            fitNote = isNew ? nil : L("The times fit your answers already.")
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = error.localizedDescription
        }
    }

    private(set) var fitNote: String?
    private static let enoughAnswers = 100

    private static func isSame(_ a: [Float], _ b: [Float]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.001 }
    }

    // MARK: Another deck

    struct Other: Identifiable, Equatable {
        let id: DeckConfigID
        let name: String
        let kind: TimingPlan.Kind
        let decks: Int
        let plan: TimingPlan
    }

    /// The times of other decks, for a start.
    var others: [Other] {
        context.allConfig.filter { $0.config.id != options?.id }
            .map { Other(id: $0.config.id, name: $0.config.name, kind: TimingPlan($0.config.config).kind, decks: Int($0.useCount), plan: TimingPlan($0.config.config)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The exam and the goal stay: they belong to this deck.
    func take(_ other: Other) {
        let exam = plan.exam
        let goal = plan.goal
        plan = other.plan
        if plan.kind == .exam { plan.exam = exam ?? other.plan.exam }
        // A goal counts the cards of its own deck.
        plan.goal = goal
        if plan.kind == .goal, goal == nil { startGoal(cards: other.plan.goal?.cards) }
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
        let had = plan.kind
        plan.kind = kind
        switch kind {
        case .automatic, .own:
            // The number of new cards was the one of the goal or the exam.
            if had == .goal || had == .exam, let usualNewPerDay { plan.newPerDay = usualNewPerDay }
        case .goal:
            if plan.goal == nil { startGoal() }
        case .exam:
            let future = [exam, plan.exam].compactMap(\.self).first { $0 > .now }
            plan.exam = future ?? Calendar.current.date(byAdding: .day, value: 56, to: .now)
        }
    }

    /// New cards a day, from before a plan has changed them.
    private var usualNewPerDay: Int? {
        options.map { TimingMark(in: $0.config.other)?.before?.newPerDay ?? $0.config.newPerDay }
    }

    // MARK: The goal

    var goalWay: StudyGoal.Way? { plan.goal?.way(waiting: waiting, started: started, free: freeDays) }

    /// Counts from now on. A month, and not everything at once.
    func startGoal(cards: Int? = nil) {
        plan.goal = StudyGoal(
            cards: cards ?? min(max(waiting, 1), 90), day: Calendar.current.date(byAdding: .day, value: 30, to: .now) ?? .now,
            start: .now, started: started
        )
    }

    // MARK: Saving

    /// Whether it worked; if not, `error` says why.
    func save() async -> Bool {
        guard var new = options, !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        var plan = plan
        if plan.kind == .exam, let way { plan.newPerDay = way.newPerDay }
        if plan.kind == .goal, let goalWay { plan.newPerDay = goalWay.newPerDay }
        new.config = plan.applied(to: new.config)
        if let fit { new.config.fsrsParams6 = fit.weights.values }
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
            fit = nil
            fitNote = nil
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
