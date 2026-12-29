//
//  SchedulerService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
public struct SchedulerService: Sendable {
    /// Full queue fetch including scheduling states and pre-computed next intervals.
    public var getQueuedCards: @Sendable (_ fetchLimit: Int32) throws -> QueuedCardsResult
    /// Answer with scheduling states previously returned by getQueuedCards.
    public var answerReviewCard: @Sendable (_ cardId: CardID, _ rating: Rating, _ timeSpent: UInt32, _ states: ReviewSchedulingStates) throws -> Void
    /// The engine forgets its queue when anything is saved without undo. An
    /// answer given right after that is taken back in the cards, but not in the
    /// queue: the card does not come up again until the queue is gathered anew.
    /// Older undo steps are gone by then.
    public var gatherAnew: @Sendable () throws -> Void
}

extension SchedulerService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            getQueuedCards: { fetchLimit in
                func fetch() throws -> QueuedCardsResult {
                    try backend.invoke(.getQueuedCards(fetchLimit: UInt32(clamping: max(0, fetchLimit))))
                }
                var queue: QueuedCardsResult
                do {
                    queue = try fetch()
                } catch let error as BackendError where error.message.contains("without updating queue") {
                    // Otherwise it says so every time, also in the next round.
                    try backend.gatherStudyQueueAnew()
                    queue = try fetch()
                }
                if let head = queue.cards.first,
                   let labels = try? backend.invoke(.describeNextStates(head.states)),
                   labels.count == Rating.allCases.count,
                   labels.values.allSatisfy({ !$0.isEmpty }) {
                    queue.cards[0].nextIntervals = labels
                }
                return queue
            },
            answerReviewCard: { cardId, rating, timeSpent, states in
                try backend.invoke(.answerReviewCard(
                    cardId: cardId, rating: rating, timeSpentMs: timeSpent, states: states
                ))
            },
            gatherAnew: { try backend.gatherStudyQueueAnew() }
        )
    }()
}

extension SchedulerService: TestDependencyKey {
    public static let testValue = SchedulerService()
}

extension DependencyValues {
    public var schedulerService: SchedulerService {
        get { self[SchedulerService.self] }
        set { self[SchedulerService.self] = newValue }
    }
}
