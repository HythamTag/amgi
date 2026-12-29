//
//  SchedulerLiveTests.swift
//  AnkiProtoBridgeTests
//
//  Created by Vladimir Gusev on 13.09.2026.
//

import Foundation
import Testing
import AnkiKit
@testable import AnkiProtoBridge
@testable import AnkiBackend

@Suite struct SchedulerLiveTests {
    private func addCard(_ backend: AnkiBackend) throws -> CardID {
        let names = try backend.invoke(.notetypeNames)
        let basic = try #require(names.first { $0.name == "Basic" })
        var template = try backend.invoke(.newNote(notetypeId: basic.id))
        template.fields[0] = "front"
        template.fields[1] = "back"
        let noteId: NoteID = try backend.invoke(.addNote(template: template, deckId: DeckID(1)))
        return try #require(try backend.invoke(.cardIDsOfNote(id: noteId)).first)
    }

    @Test func setDueDate_promotesANewCardToReview() throws {
        try withScratchCollection("sched-due") { backend, _ in
            let card = try addCard(backend)
            // CardType: 0 = new, 2 = review. CardQueue: 0 = new, 2 = review.
            #expect(try backend.invoke(.getCard(id: card)).type == 0)

            try backend.invoke(.setDueDate(cardIds: [card], days: "5"))

            let rescheduled = try backend.invoke(.getCard(id: card))
            #expect(rescheduled.type == 2, "setDueDate must convert a new card to review")
            #expect(rescheduled.queue == 2)
            #expect(rescheduled.ivl == 5)
        }
    }

    @Test func scheduleCardsAsNew_undoesTheScheduling() throws {
        try withScratchCollection("sched-as-new") { backend, _ in
            let card = try addCard(backend)
            try backend.invoke(.setDueDate(cardIds: [card], days: "5"))
            #expect(try backend.invoke(.getCard(id: card)).type == 2)

            try backend.invoke(.scheduleCardsAsNew(cardIds: [card], log: false))
            #expect(try backend.invoke(.getCard(id: card)).type == 0)
        }
    }

    /// "Reset" on the Progress page: the cards are new again, in their old
    /// order, and the misses are gone.
    @Test func scheduleCardsAsNew_keepsTheOrderAndForgetsTheMisses() throws {
        try withScratchCollection("sched-reset") { backend, _ in
            let first = try addCard(backend)
            let position = try backend.invoke(.getCard(id: first)).due
            try backend.invoke(.setDueDate(cardIds: [first], days: "5"))
            _ = try addCard(backend)
            let started = try backend.invoke(.searchCardIds(query: "deck:\"Default\" -is:new"))
            #expect(started == [first])

            try backend.invoke(.scheduleCardsAsNew(cardIds: started, log: true, restorePosition: true, resetCounts: true))

            let card = try backend.invoke(.getCard(id: first))
            #expect(card.type == 0)
            #expect(card.due == position)
            #expect(card.reps == 0 && card.lapses == 0)
            #expect(try backend.invoke(.searchCardIds(query: "-is:new")).isEmpty)
            #expect(try backend.invoke(.searchCardIds(query: "deck:*")).count == 2)
        }
    }

    /// "My own times" writes the first time twice. A first right answer takes
    /// the second step of the engine, so without that it would skip the first
    /// time.
    @Test func aFirstRightAnswerTakesTheSecondStep() throws {
        try withScratchCollection("sched-own-times") { backend, _ in
            let card = try addCard(backend)
            let context = try backend.invoke(.deckConfigsForUpdate(deckId: DeckID(1)))
            var config = try #require(context.allConfig.first?.config)
            config.config.learnSteps = [10, 10, 1440, 4320]
            config.config.other = Data(#"{"amgiTiming":{"kind":"own"}}"#.utf8)
            try backend.invoke(.updateDeckConfigs(UpdateDeckConfigsRequest(targetDeckID: DeckID(1), configs: [config])))
            let saved = try backend.invoke(.deckConfig(for: config.id))
            #expect(saved.config.learnSteps == [10, 10, 1440, 4320])
            #expect(String(decoding: saved.config.other, as: UTF8.self).contains("amgiTiming"))

            func answer() throws {
                let queued: QueuedCardsResult = try backend.invoke(.getQueuedCards(fetchLimit: 1))
                let entry = try #require(queued.cards.first)
                try #require(entry.card.id == card)
                try backend.invoke(.answerReviewCard(cardId: card, rating: .good, timeSpentMs: 1000, states: entry.states))
            }
            try answer()
            // CardQueue: 1 = learning today, 3 = learning on a later day.
            #expect(try backend.invoke(.getCard(id: card)).queue == 1, "10 minutes, not a day")
            try answer()
            let later = try backend.invoke(.getCard(id: card))
            #expect(later.queue == 3, "then 1 day")
        }
    }

    @Test func answerReviewCard_usesTheStatesFromGetQueuedCards() throws {
        try withScratchCollection("sched-answer-review") { backend, _ in
            _ = try addCard(backend)

            let queued: QueuedCardsResult = try backend.invoke(.getQueuedCards(fetchLimit: 1))
            let entry = try #require(queued.cards.first)
            #expect(entry.card.reps == 0)

            try backend.invoke(
                .answerReviewCard(
                    cardId: entry.card.id,
                    rating: .good,
                    timeSpentMs: 1_500,
                    states: entry.states
                )
            )

            let answered = try backend.invoke(.getCard(id: entry.card.id))
            #expect(answered.reps == 1)
            #expect(answered.type != 0, "an answered new card leaves the new queue")

            let today = try backend.invoke(.graphs(search: "deck:*", days: 31)).today
            #expect(today.answerCount == 1)
        }
    }

    @Test func customStudy_liftsADeckPinnedToZeroNewCards() throws {
        try withScratchCollection("sched-extend") { backend, _ in
            _ = try addCard(backend)
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 1)

            let context = try backend.invoke(.deckConfigsForUpdate(deckId: DeckID(1)))
            var preset = try #require(context.allConfig.first?.config)
            preset.config.newPerDay = 0
            try backend.invoke(
                .updateDeckConfigs(
                    UpdateDeckConfigsRequest(targetDeckID: DeckID(1), configs: [preset])
                )
            )
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 0)

            #expect(try backend.invoke(.customStudyDefaults(deckId: DeckID(1))).availableNew == 1)
            #expect(try backend.invoke(.studyOutlook).hasMoreNew)
            try backend.invoke(.customStudy(deckId: DeckID(1), .moreNew(1)))
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 1)
        }
    }

    @Test func customStudy_gathersTheTaggedCardsInASessionDeck() throws {
        try withScratchCollection("sched-cram") { backend, _ in
            let card = try addCard(backend)
            try backend.invoke(.customStudy(deckId: DeckID(1), .cram(limit: 10, tags: [])))

            let session = try backend.invoke(.getCurrentDeck)
            #expect(session.id != DeckID(1))
            #expect(try backend.invoke(.getCard(id: card)).did == session.id)
            #expect(try backend.invoke(.getCard(id: card)).odid == DeckID(1))

            #expect(throws: (any Error).self, "no card has the tag") {
                try backend.invoke(.customStudy(deckId: DeckID(1), .cram(limit: 10, tags: ["missing"])))
            }
        }
    }

    @Test func studyDeck_borrowsExactlyTheChosenCards() throws {
        try withScratchCollection("sched-chosen") { backend, _ in
            let cards = [try addCard(backend), try addCard(backend), try addCard(backend)]
            let deck = try backend.invoke(.studyDeck(StudyRound(cards: [cards[0], cards[2]]), name: "Chosen"))
            func decks() throws -> [DeckID] { try cards.map { try backend.invoke(.getCard(id: $0)).did } }
            #expect(try decks() == [deck, DeckID(1), deck])

            #expect(try backend.invoke(.studyDeck(StudyRound(cards: [cards[1]]), name: "Chosen", reusing: deck)) == deck)
            #expect(try decks() == [DeckID(1), deck, DeckID(1)], "the first two are home again")

            try backend.invoke(.emptyFilteredDeck(deckId: deck))
            try backend.invoke(.suspendCards(cardIds: [cards[1]]))
            #expect(throws: (any Error).self, "a paused card can't be studied") {
                try backend.invoke(.studyDeck(StudyRound(cards: [cards[1]]), name: "Chosen", reusing: deck))
            }
        }
    }

    @Test func theWeakestFirst_leavesNewCardsForTheEnd() throws {
        try withScratchCollection("sched-weakest") { backend, _ in
            let cards = [try addCard(backend), try addCard(backend), try addCard(backend)]
            try backend.invoke(.setDueDate(cardIds: [cards[1]], days: "4"))
            let deck = try backend.invoke(.studyDeck(StudyRound(cards: cards, order: .weakest, counts: false), name: "Chosen"))
            try backend.invoke(.setCurrentDeck(deckId: deck))
            let first = try #require(try backend.invoke(.getQueuedCards(fetchLimit: 3)).cards.first)
            #expect(first.card.id == cards[1])
        }
    }

    @Test func aRoundThatDoesNotCount_leavesEveryCardAsItWas() throws {
        try withScratchCollection("sched-practise") { backend, _ in
            let cards = [try addCard(backend), try addCard(backend), try addCard(backend)]
            try backend.invoke(.setDueDate(cardIds: [cards[1]], days: "4"))
            func state() throws -> [[Int64]] {
                try cards.map {
                    let card = try backend.invoke(.getCard(id: $0))
                    return [card.did.rawValue, Int64(card.type), Int64(card.due), Int64(card.ivl), Int64(card.reps)]
                }
            }
            let before = try state()

            let deck = try backend.invoke(.studyDeck(StudyRound(cards: cards, limit: 2, counts: false), name: "Chosen"))
            try backend.invoke(.setCurrentDeck(deckId: deck))
            var answered: [CardID] = []
            while let next = try backend.invoke(.getQueuedCards(fetchLimit: 1)).cards.first, answered.count < 9 {
                try backend.invoke(.answerReviewCard(
                    cardId: next.card.id, rating: answered.isEmpty ? .again : .good, timeSpentMs: 1000, states: next.states
                ))
                answered.append(next.card.id)
            }
            // The first one was wrong and came once more.
            #expect(answered == [cards[0], cards[1], cards[0]])
            try backend.invoke(.removeDecks(deckIds: [deck]))
            #expect(try state() == before)
        }
    }

    @Test func unburyDeck_bringsABuriedCardBack() throws {
        try withScratchCollection("sched-unbury") { backend, _ in
            let card = try addCard(backend)
            try backend.invoke(.buryCards(cardIds: [card]))
            #expect(try backend.invoke(.studyOutlook).hasBuried)
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 0)

            try backend.invoke(.unburyDeck(deckId: DeckID(1)))
            #expect(try backend.invoke(.deckCounts(for: DeckID(1)))?.newCount == 1)
        }
    }

    @Test func setDeck_movesTheCard() throws {
        try withScratchCollection("cards-deck") { backend, _ in
            let card = try addCard(backend)
            let target: DeckCreation = try backend.invoke(
                .addDeck(template: backend.invoke(.newDeck), name: "Other")
            )
            try backend.invoke(.setDeck(cardIds: [card], deckId: target.id))
            #expect(try backend.invoke(.getCard(id: card)).did == target.id)
        }
    }

    @Test func cardInfo_tellsWhereACardIsAndHowItWasAnswered() throws {
        try withScratchCollection("cards-info") { backend, _ in
            let card = try addCard(backend)
            var info: CardInfo = try backend.invoke(.cardInfo(id: card))
            #expect(info.deck == "Default")
            #expect(info.notetype == "Basic")
            #expect(info.history.isEmpty)
            #expect(info.latestReview == nil)

            let entry = try #require(try backend.invoke(.getQueuedCards(fetchLimit: 1)).cards.first)
            try backend.invoke(.answerReviewCard(
                cardId: card, rating: .good, timeSpentMs: 4000, states: entry.states
            ))
            info = try backend.invoke(.cardInfo(id: card))
            #expect(info.reviews == 1)
            #expect(info.history.map(\.rating) == [.good])
            #expect(info.totalTime == 4)
        }
    }

    @Test func setFlag_andRemoveCards() throws {
        try withScratchCollection("cards-flag") { backend, _ in
            let card = try addCard(backend)
            #expect(try backend.invoke(.getCard(id: card)).flags & 0b111 == 0)

            try backend.invoke(.setFlag(cardIds: [card], flag: 3))
            #expect(try backend.invoke(.getCard(id: card)).flags & 0b111 == 3)

            try backend.invoke(.removeCards(cardIds: [card]))
            #expect(throws: (any Error).self) { try backend.invoke(.getCard(id: card)) }
        }
    }
}
