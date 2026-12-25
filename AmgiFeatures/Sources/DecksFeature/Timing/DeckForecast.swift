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

    init(
        _ plan: TimingPlan, waiting: Int, due: [Int: Int], days: Int, free: Set<Int>, exams: [Int],
        lectures: TimingForecast.Lectures = TimingForecast.Lectures(), goal: StudyGoal.Way? = nil
    ) {
        // A goal takes only some of the cards that wait.
        let coming = goal?.left ?? waiting
        cards = TimingForecast.cardsPerDay(plan, waiting: coming, due: due, days: days, free: free, exams: exams, lectures: lectures)
        self.waiting = waiting
        let known = TimingForecast.lastNewDay(waiting: coming, perDay: plan.newPerDay, free: free)
        lastNewDay = lectures.coming.isEmpty ? known : TimingForecast
            .newCards(perDay: plan.newPerDay, waiting: waiting, lectures: lectures, days: days, free: free)
            .lastIndex { $0.all > 0 } ?? known
    }
}

/// The way to an exam, in words that fit on a folder.
package struct ExamOutlook: Equatable, Sendable {
    package let newPerDay: Int
    package let mostPerDay: Int
    /// Counted from today.
    package let lastNewDay: Int
    package let isLate: Bool
}

extension CardCountsSeries {
    /// Cards that were seen at least once.
    var started: Int {
        let all = includingInactive
        return all.learn + all.relearn + all.young + all.mature
    }

    /// Every card, also those that are left out.
    var total: Int {
        let all = includingInactive
        return all.newCards + all.learn + all.relearn + all.young + all.mature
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
    ///   - lectures: those still to come, when the deck learns until the exam.
    package func forecast(
        of deck: DeckInfo, days: Int, free: Set<Int> = [], exams: [Int] = [], lectures: ComingLectures? = nil
    ) async throws -> DeckForecast {
        let (plan, graphs) = try await load(deck)
        let way = way(plan, graphs, lectures: lectures, free: free)
        return DeckForecast(
            plan, waiting: graphs.cardCounts.excludingInactive.newCards,
            due: graphs.futureDue.futureDue, days: days, free: free, exams: exams, lectures: way?.lectures ?? .init(),
            goal: goal(plan, graphs, free: free)
        )
    }

    /// How far a deck is with its goal. `nil` without one.
    package func goal(of deck: DeckInfo, free: Set<Int> = []) async throws -> GoalOutlook? {
        let (plan, graphs) = try await load(deck)
        guard let goal = plan.goal, let way = self.goal(plan, graphs, free: free) else { return nil }
        return GoalOutlook(
            cards: goal.cards, done: way.done, day: goal.day, newPerDay: way.newPerDay, isReached: way.isReached, isLate: way.isLate
        )
    }

    private func goal(_ plan: TimingPlan, _ graphs: GraphsSnapshot, free: Set<Int>) -> StudyGoal.Way? {
        guard plan.kind == .goal else { return nil }
        let counts = graphs.cardCounts
        return plan.goal?.way(waiting: counts.excludingInactive.newCards, started: counts.started, free: free)
    }

    /// How a deck gets to its exam. `nil` when it does not learn for one.
    package func outlook(of deck: DeckInfo, free: Set<Int> = [], lectures: ComingLectures? = nil) async throws -> ExamOutlook? {
        let (plan, graphs) = try await load(deck)
        return way(plan, graphs, lectures: lectures, free: free).map {
            ExamOutlook(newPerDay: $0.newPerDay, mostPerDay: $0.mostPerDay, lastNewDay: $0.lastNewDay, isLate: $0.isLate)
        }
    }

    private func load(_ deck: DeckInfo) async throws -> (TimingPlan, GraphsSnapshot) {
        let context = try await deckClient.fetchDeckConfigContext(deck.id)
        let options = try await deckClient.getDeckConfig(deck.id).applying(context.currentDeck?.limits)
        return (TimingPlan(options.config), try await statsClient.fetchGraphs(DeckSearch.term(deck.name), 1))
    }

    private func way(
        _ plan: TimingPlan, _ graphs: GraphsSnapshot, lectures: ComingLectures?, free: Set<Int>
    ) -> TimingForecast.Way? {
        guard plan.kind == .exam, let exam = plan.exam else { return nil }
        return TimingForecast.way(
            to: exam, quietDays: plan.quietDays, waiting: graphs.cardCounts.excludingInactive.newCards,
            total: graphs.cardCounts.total, lectures: lectures, free: free
        )
    }
}
