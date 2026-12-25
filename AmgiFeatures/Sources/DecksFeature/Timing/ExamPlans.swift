//
//  ExamPlans.swift
//  DecksFeature
//

import AnkiClients
package import AnkiKit
import AppCore
import AppShared
import Dependencies
package import Foundation
import OSLog

/// Keeps the goals and the plans "until the exam" right: each day there are
/// fewer days, and perhaps more cards. After the exam a deck goes back to how it was.
@MainActor
package struct ExamPlans {
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.statsClient) private var statsClient
    @Dependency(\.collectionStore) private var store

    package init() {}

    /// Does something only once a day, or when an exam has moved.
    /// - Parameters:
    ///   - exam: the exam of the folder whose deck this is.
    ///   - lectures: those of the folder that are still to come.
    ///   - days: free days get no new cards, so the others get more.
    ///   - always: also when it was done today, because something else changed.
    package func refresh(
        exam: (DeckInfo) -> Date?, lectures: (DeckInfo) -> ComingLectures? = { _ in nil },
        days: StudyDays = StudyDays(), always: Bool = false, now: Date = .now
    ) async {
        do {
            let decks = try await store.tree().flattened().filter { !$0.isFiltered }
            guard let first = decks.first else { return }
            let context = try await deckClient.fetchDeckConfigContext(first.id)
            let marked = context.allConfig.map(\.config).filter { TimingMark(in: $0.config.other)?.kind.hasDays == true }
            guard !marked.isEmpty else { return }

            var users: [DeckConfigID: [DeckInfo]] = [:]
            for deck in decks { users[try await deckClient.getDeckConfig(deck.id).id, default: []].append(deck) }
            var hasChanged = false
            for options in marked {
                // The tree lists a deck before those inside it.
                guard let deck = users[options.id]?.first else { continue }
                if try await refresh(
                    options, of: deck, exam: exam(deck), lectures: lectures(deck), days: days, always: always, now: now
                ) { hasChanged = true }
            }
            if hasChanged { store.apply(CollectionChanges(deck: true, studyQueues: true)) }
        } catch is CancellationError {
            return
        } catch {
            // Tomorrow is another day, and the plan of yesterday still works.
            Log.decks.error("Could not refresh the exam plans: \(error)")
        }
    }

    private func refresh(
        _ shared: DeckConfig, of deck: DeckInfo, exam: Date?, lectures: ComingLectures?, days: StudyDays, always: Bool, now: Date
    ) async throws -> Bool {
        let context = try await deckClient.fetchDeckConfigContext(deck.id)
        var options = shared.applying(context.currentDeck?.limits)
        let old = options.config
        guard let change = Self.change(old, exam: exam, always: always, now: now) else { return false }
        switch change {
        case .over(let config):
            options.config = config
        case .plan(var plan):
            let graphs = try await statsClient.fetchGraphs(DeckSearch.term(deck.name), 1)
            let waiting = graphs.cardCounts.excludingInactive.newCards
            if plan.kind == .goal {
                let way = plan.goal?.way(
                    waiting: waiting, started: graphs.cardCounts.started, free: days.freeOffsets(from: .today(now)), now: now
                )
                if let way { plan.newPerDay = way.newPerDay }
            } else if let date = plan.exam,
               let way = TimingForecast.way(
                to: date, quietDays: plan.quietDays, waiting: waiting, total: graphs.cardCounts.total, lectures: lectures,
                free: days.freeOffsets(from: .today(now)), now: now
               ), way.daysLeft > 0 {
                plan.newPerDay = way.newPerDay
            }
            options.config = plan.applied(to: old, now: now)
        }
        guard options.config != old else { return false }
        try await deckClient.updateDeckConfig(
            deck.id, options, false, context.fsrs,
            context.newCardsIgnoreReviewLimit, context.applyAllParentLimits, context.fsrsHealthCheck
        )
        return true
    }

    enum Change: Equatable {
        /// The exam is over; these are the options from before.
        case over(DeckConfig.Config)
        /// The plan needs new numbers.
        case plan(TimingPlan)
    }

    /// `nil` when the plan is from today and its exam has not moved.
    nonisolated static func change(
        _ config: DeckConfig.Config, exam: Date?, always: Bool = false, now: Date, calendar: Calendar = .current
    ) -> Change? {
        guard let mark = TimingMark(in: config.other), mark.kind.hasDays else { return nil }
        var plan = TimingPlan(config)
        if mark.kind == .goal {
            return always || mark.day != TimingMark.day(now, calendar: calendar) ? .plan(plan) : nil
        }
        // The mark keeps whole seconds.
        let moved = exam.map { abs($0.timeIntervalSince(plan.exam ?? .distantPast)) >= 60 } ?? false
        if moved { plan.exam = exam }
        guard let date = plan.exam else { return nil }
        if calendar.days(from: now, to: date) < 0 {
            plan.kind = .automatic
            if let new = mark.before?.newPerDay { plan.newPerDay = new }
            return .over(plan.applied(to: config, now: now, calendar: calendar))
        }
        guard moved || always || mark.day != TimingMark.day(now, calendar: calendar) else { return nil }
        return .plan(plan)
    }
}

extension TimingPlan.Kind {
    /// The number of new cards depends on the days that are left.
    var hasDays: Bool { self == .goal || self == .exam }
}

extension DeckConfig {
    /// A deck can have numbers of its own that win over its options.
    func applying(_ limits: DeckConfigsForUpdate.CurrentDeck.Limits?) -> DeckConfig {
        var result = self
        if let new = limits?.new { result.config.newPerDay = new }
        if let review = limits?.review { result.config.reviewsPerDay = review }
        if let retention = limits?.desiredRetention { result.config.desiredRetention = retention }
        return result
    }
}
