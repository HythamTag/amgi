//
//  DeckProgressModelTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Testing
@testable import DecksFeature

@Suite("Progress page")
@MainActor
struct DeckProgressModelTests {
    private struct Call: Equatable {
        let change: CardChange
        let cards: [CardID]
    }

    private func model(finds cards: [CardID], searches: LockIsolated<[String]>, calls: LockIsolated<[Call]>) -> DeckProgressModel {
        var client = CardClient()
        client.search = { query in
            searches.withValue { $0.append(query) }
            return cards
        }
        client.change = { change, cards in
            calls.withValue { $0.append(Call(change: change, cards: cards)) }
        }
        return withDependencies {
            $0.cardClient = client
        } operation: {
            let store = CollectionStore()
            return withDependencies { $0.collectionStore = store } operation: {
                DeckProgressModel(deck: DeckInfo(id: DeckID(1), name: "Robotics"))
            }
        }
    }

    @Test func aResetTakesOnlyStartedCardsThatAreNotPaused() async {
        let searches = LockIsolated<[String]>([]), calls = LockIsolated<[Call]>([])
        let model = model(finds: [CardID(7), CardID(8)], searches: searches, calls: calls)
        await model.reset(.missed, keepOrder: true, forgetMisses: false)
        #expect(searches.value == ["\(DeckSearch.term("Robotics")) -is:new -is:suspended prop:lapses>=4"])
        #expect(calls.value == [Call(change: .forget(keepOrder: true, forgetMisses: false), cards: [CardID(7), CardID(8)])])
        #expect(model.done != nil && !model.isWorking)
        model.hideDone()
        #expect(model.done == nil)
    }

    @Test func sevenDaysAreTodayAndSixMore() async {
        let calls = LockIsolated<[Call]>([])
        let model = model(finds: [CardID(7)], searches: LockIsolated([]), calls: calls)
        await model.spread(over: 7)
        #expect(calls.value == [Call(change: .setDueDate("0-6"), cards: [CardID(7)])])
    }

    @Test func nothingFoundChangesNothing() async {
        let calls = LockIsolated<[Call]>([])
        let model = model(finds: [], searches: LockIsolated([]), calls: calls)
        await model.pause()
        #expect(calls.value.isEmpty && model.done == nil)
    }

    @Test func theTimeADayCountsAlsoDaysWithoutStudy() {
        var reviews = ReviewCountsAndTimes()
        #expect(DeckProgressModel.minutesPerDay(reviews) == nil)
        reviews.time[0] = .init(learn: 30 * 60_000, mature: 60 * 60_000)
        #expect(DeckProgressModel.minutesPerDay(reviews) == 3)
    }
}
