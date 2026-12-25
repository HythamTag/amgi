//
//  SchedulerRequests.swift
//  AnkiProtoBridge
//
//  Created by Vladimir Gusev on 07.05.2026.
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

// MARK: - answerCard (simple — no scheduling state)

extension Request where Response == Void {
    /// Submits an answer with pre-computed scheduling states fetched
    /// alongside the queue (via `getQueuedCards`). Token bytes are
    /// passed through opaque — the bridge handles encode/decode.
    public static func answerReviewCard(
        cardId: CardID,
        rating: Rating,
        timeSpentMs: UInt32,
        states: ReviewSchedulingStates
    ) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.answerCard,
            encode: {
                let currentState = try Anki_Scheduler_SchedulingState(serializedBytes: states.current.bytes)
                let newStateBytes: Data = switch rating {
                case .again: states.again.bytes
                case .hard:  states.hard.bytes
                case .good:  states.good.bytes
                case .easy:  states.easy.bytes
                }
                let newState = try Anki_Scheduler_SchedulingState(serializedBytes: newStateBytes)

                var proto = Anki_Scheduler_CardAnswer()
                proto.cardID = cardId.rawValue
                proto.currentState = currentState
                proto.newState = newState
                proto.rating = protoRating(rating)
                proto.answeredAtMillis = Date().ankiMillis
                proto.millisecondsTaken = timeSpentMs
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Empties a filtered deck — moves its cards back to their home
    /// decks and resets the filtered deck to empty.
    public static func emptyFilteredDeck(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.emptyFilteredDeck,
            encode: {
                var proto = Anki_Decks_DeckId()
                proto.did = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Starts a custom study; see `CustomStudy`.
    public static func customStudy(deckId: DeckID, _ study: CustomStudy) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.customStudy,
            encode: {
                var proto = Anki_Scheduler_CustomStudyRequest()
                proto.deckID = deckId.rawValue
                switch study {
                case .moreNew(let count): proto.newLimitDelta = Int32(clamping: count)
                case .moreReviews(let count): proto.reviewLimitDelta = Int32(clamping: count)
                case .forgotten(let days): proto.forgotDays = UInt32(clamping: days)
                case .ahead(let days): proto.reviewAheadDays = UInt32(clamping: days)
                case .previewNew(let days): proto.previewDays = UInt32(clamping: days)
                case .cram(let limit, let tags):
                    var cram = Anki_Scheduler_CustomStudyRequest.Cram()
                    cram.kind = .all
                    cram.cardLimit = UInt32(clamping: limit)
                    cram.tagsToInclude = tags
                    proto.cram = cram
                }
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Brings every buried card of the deck and its subdecks back today.
    public static func unburyDeck(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.unburyDeck,
            encode: {
                var proto = Anki_Scheduler_UnburyDeckRequest()
                proto.deckID = deckId.rawValue
                proto.mode = .all
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Suspends the given cards — they leave every queue until manually
    /// unsuspended.
    public static func suspendCards(cardIds: [CardID]) -> Self {
        buryOrSuspend(cardIds: cardIds, mode: .suspend)
    }

    /// Buries the given cards — hidden until the next day rolls over.
    /// Uses the user-initiated mode, not the scheduler's sibling burying.
    public static func buryCards(cardIds: [CardID]) -> Self {
        buryOrSuspend(cardIds: cardIds, mode: .buryUser)
    }

    /// Puts suspended or buried cards back into their queues.
    public static func restoreCards(cardIds: [CardID]) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.restoreBuriedAndSuspendedCards,
            encode: {
                var proto = Anki_Cards_CardIds()
                proto.cids = cardIds.map(\.rawValue)
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    private static func buryOrSuspend(
        cardIds: [CardID],
        mode: Anki_Scheduler_BuryOrSuspendCardsRequest.Mode
    ) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.buryOrSuspendCards,
            encode: {
                var proto = Anki_Scheduler_BuryOrSuspendCardsRequest()
                proto.cardIds = cardIds.map(\.rawValue)
                proto.mode = mode
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Resets the given cards to "new" state. `log: true` records the
    /// operation in the undo stack.
    /// - Parameters:
    ///   - restorePosition: back to the place among the new cards that a card
    ///     had before it was first shown, instead of to the end.
    ///   - resetCounts: also sets the numbers of answers and misses to zero.
    public static func scheduleCardsAsNew(
        cardIds: [CardID], log: Bool, restorePosition: Bool = false, resetCounts: Bool = false
    ) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.scheduleCardsAsNew,
            encode: {
                var proto = Anki_Scheduler_ScheduleCardsAsNewRequest()
                proto.cardIds = cardIds.map(\.rawValue)
                proto.log = log
                proto.restorePosition = restorePosition
                proto.resetCounts = resetCounts
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    public static func setDueDate(cardIds: [CardID], days: String) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.setDueDate,
            encode: {
                var proto = Anki_Scheduler_SetDueDateRequest()
                proto.cardIds = cardIds.map(\.rawValue)
                proto.days = days
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }
}

// MARK: - Custom study defaults, study outlook

extension Request where Response == CustomStudyDefaults {
    /// What the deck still offers beyond today's limits.
    public static func customStudyDefaults(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.customStudyDefaults,
            encode: {
                var proto = Anki_Scheduler_CustomStudyDefaultsRequest()
                proto.deckID = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { bytes in
                let proto = try Anki_Scheduler_CustomStudyDefaultsResponse(serializedBytes: bytes)
                return CustomStudyDefaults(
                    availableNew: Int(proto.availableNew) + Int(proto.availableNewInChildren),
                    availableReviews: Int(proto.availableReview) + Int(proto.availableReviewInChildren),
                    tags: proto.tags.map(\.name)
                )
            }
        )
    }
}

extension Request where Response == StudyOutlook {
    /// Why the current deck has nothing left to study.
    public static var studyOutlook: Self {
        .empty(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.congratsInfo,
            decode: { bytes in
                let proto = try Anki_Scheduler_CongratsInfoResponse(serializedBytes: bytes)
                return StudyOutlook(
                    learningCount: Int(proto.learnRemaining),
                    secondsUntilNextLearning: Int(proto.secsUntilNextLearn),
                    hasMoreNew: proto.newRemaining,
                    hasMoreReviews: proto.reviewRemaining,
                    hasBuried: proto.haveSchedBuried || proto.haveUserBuried
                )
            }
        )
    }
}

// MARK: - rebuildFilteredDeck

extension Request where Response == Int {
    /// Rebuilds a filtered deck and returns the number of cards moved
    /// into it. Wraps `OpChangesWithCount` and surfaces just the count.
    public static func rebuildFilteredDeck(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.rebuildFilteredDeck,
            encode: {
                var proto = Anki_Decks_DeckId()
                proto.did = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { bytes in
                let resp = try Anki_Collection_OpChangesWithCount(serializedBytes: bytes)
                return Int(resp.count)
            }
        )
    }
}

extension Request where Response == [Rating: String] {
    package static func describeNextStates(_ states: ReviewSchedulingStates) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.describeNextStates,
            encode: {
                var input = Anki_Scheduler_SchedulingStates()
                input.current = try .init(serializedBytes: states.current.bytes)
                input.again = try .init(serializedBytes: states.again.bytes)
                input.hard = try .init(serializedBytes: states.hard.bytes)
                input.good = try .init(serializedBytes: states.good.bytes)
                input.easy = try .init(serializedBytes: states.easy.bytes)
                return try input.serializedData()
            },
            decode: { bytes in
                let labels = try Anki_Generic_StringList(serializedBytes: bytes).vals
                return Dictionary(uniqueKeysWithValues: zip(Rating.allCases, labels))
            }
        )
    }
}

// MARK: - getQueuedCards

extension Request where Response == QueuedCardsResult {
    /// Returns the next batch of due cards along with pre-computed
    /// scheduling states (opaque tokens) and next-interval display
    /// strings for each rating button.
    public static func getQueuedCards(fetchLimit: UInt32) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.getQueuedCards,
            encode: {
                var proto = Anki_Scheduler_GetQueuedCardsRequest()
                proto.fetchLimit = fetchLimit
                return try proto.serializedData()
            },
            decode: { bytes in
                let resp = try Anki_Scheduler_QueuedCards(serializedBytes: bytes)
                var cards: [QueuedReviewCard] = []
                cards.reserveCapacity(resp.cards.count)
                for queued in resp.cards {
                    guard queued.hasCard else { continue }
                    let states = ReviewSchedulingStates(
                        current: SchedulingStateToken(try queued.states.current.serializedData()),
                        again:   SchedulingStateToken(try queued.states.again.serializedData()),
                        hard:    SchedulingStateToken(try queued.states.hard.serializedData()),
                        good:    SchedulingStateToken(try queued.states.good.serializedData()),
                        easy:    SchedulingStateToken(try queued.states.easy.serializedData())
                    )
                    let intervals: [Rating: String] = [
                        .again: formatInterval(scheduledSecs(queued.states.again)),
                        .hard:  formatInterval(scheduledSecs(queued.states.hard)),
                        .good:  formatInterval(scheduledSecs(queued.states.good)),
                        .easy:  formatInterval(scheduledSecs(queued.states.easy)),
                    ]
                    cards.append(QueuedReviewCard(
                        card: CardRecord(queued.card),
                        states: states,
                        nextIntervals: intervals
                    ))
                }
                return QueuedCardsResult(
                    cards: cards,
                    newCount: Int(resp.newCount),
                    learningCount: Int(resp.learningCount),
                    reviewCount: Int(resp.reviewCount)
                )
            }
        )
    }
}

// MARK: - computeFsrsParams

extension Request where Response == FsrsOptimizeResult {
    /// Optimizes the FSRS weights for the supplied training set.
    public static func computeFsrsParams(_ input: FsrsOptimizeRequest) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.computeFsrsParams,
            encode: {
                var proto = Anki_Scheduler_ComputeFsrsParamsRequest()
                proto.search = input.search
                proto.currentParams = input.currentWeights.values
                if let cutoff = input.ignoreRevlogsBefore {
                    proto.ignoreRevlogsBeforeMs = cutoff.ankiMillis
                }
                proto.numOfRelearningSteps = UInt32(clamping: max(0, input.relearningStepsPerDay))
                proto.healthCheck = input.runHealthCheck
                return try proto.serializedData()
            },
            decode: { bytes in
                let resp = try Anki_Scheduler_ComputeFsrsParamsResponse(serializedBytes: bytes)
                return FsrsOptimizeResult(
                    weights: FsrsWeights(resp.params),
                    trainingItemCount: Int(resp.fsrsItems),
                    healthCheck: resp.hasHealthCheckPassed
                        ? (resp.healthCheckPassed ? .passed : .failed)
                        : nil
                )
            }
        )
    }
}

// MARK: - simulateFsrsReview

extension Request where Response == FsrsReviewSimulation {
    public static func simulateFsrsReview(_ input: FsrsSimulationRequest) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.simulateFsrsReview,
            encode: { try makeSimulationProto(input).serializedData() },
            decode: { bytes in
                let resp = try Anki_Scheduler_SimulateFsrsReviewResponse(serializedBytes: bytes)
                return FsrsReviewSimulation(
                    accumulatedKnowledge: resp.accumulatedKnowledgeAcquisition,
                    dailyNewCount: resp.dailyNewCount.map(Int.init),
                    dailyReviewCount: resp.dailyReviewCount.map(Int.init),
                    dailyTimeCost: resp.dailyTimeCost
                )
            }
        )
    }
}

// MARK: - simulateFsrsWorkload

extension Request where Response == FsrsWorkloadSimulation {
    public static func simulateFsrsWorkload(_ input: FsrsSimulationRequest) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.simulateFsrsWorkload,
            encode: { try makeSimulationProto(input).serializedData() },
            decode: { bytes in
                let resp = try Anki_Scheduler_SimulateFsrsWorkloadResponse(serializedBytes: bytes)
                return FsrsWorkloadSimulation(
                    cost: Dictionary(uniqueKeysWithValues: resp.cost.map { (Int($0.key), $0.value) }),
                    memorized: Dictionary(uniqueKeysWithValues: resp.memorized.map { (Int($0.key), $0.value) }),
                    reviewCount: Dictionary(uniqueKeysWithValues: resp.reviewCount.map { (Int($0.key), Int($0.value)) })
                )
            }
        )
    }
}

// MARK: - Shared encoder

private func makeSimulationProto(_ input: FsrsSimulationRequest) -> Anki_Scheduler_SimulateFsrsReviewRequest {
    var proto = Anki_Scheduler_SimulateFsrsReviewRequest()
    proto.params = input.weights.values
    proto.desiredRetention = input.desiredRetention
    proto.deckSize = UInt32(clamping: max(0, input.additionalCards))
    proto.daysToSimulate = UInt32(clamping: max(1, input.daysToSimulate))
    proto.newLimit = UInt32(clamping: max(0, input.newLimit))
    proto.reviewLimit = UInt32(clamping: max(0, input.reviewLimit))
    proto.maxInterval = UInt32(clamping: max(1, input.maxIntervalDays))
    proto.search = input.search
    proto.newCardsIgnoreReviewLimit = input.newCardsIgnoreReviewLimit
    proto.historicalRetention = input.historicalRetention
    proto.learningStepCount = UInt32(clamping: max(0, input.learningStepCount))
    proto.relearningStepCount = UInt32(clamping: max(0, input.relearningStepCount))
    if let suspend = input.suspendAfterLapseCount {
        proto.suspendAfterLapseCount = UInt32(clamping: max(1, suspend))
    }
    return proto
}
