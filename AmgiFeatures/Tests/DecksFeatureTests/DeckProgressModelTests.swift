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
            // None of them was begun today.
            return query.hasSuffix("introduced:1") ? [] : cards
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
        let search = "\(DeckSearch.term("Robotics")) -is:new -is:suspended prop:lapses>=4"
        #expect(searches.value == ["\(search) introduced:1", search])
        #expect(calls.value == [Call(change: .forget(keepOrder: true, forgetMisses: false), cards: [CardID(7), CardID(8)])])
        #expect(model.done != nil && !model.isWorking)
        model.hideDone()
        #expect(model.done == nil)
    }

    @Test func cardsOfTodayDoNotWaitUntilTomorrow() async {
        let steps = LockIsolated<[String]>([])
        func deck(_ id: Int64, _ name: String, _ children: [DeckTreeNode] = []) -> DeckTreeNode {
            DeckTreeNode(id: DeckID(id), name: name.components(separatedBy: "::").last ?? name, fullName: name, children: children)
        }
        let first = deck(3, "RL::Bandits::Exam"), tree = [deck(1, "RL", [deck(2, "RL::Bandits", [first]), deck(4, "RL::Models")]), deck(5, "RLX")]
        let model = withDependencies {
            $0.cardClient.search = { query in
                // Two cards of the chapter were begun today, one in its part.
                guard query.hasSuffix("introduced:1") else { return [CardID(7), CardID(8), CardID(9)] }
                return query.contains("Exam") ? [CardID(7)] : query.contains("Models") ? [] : [CardID(7), CardID(8)]
            }
            $0.cardClient.change = { _, cards in steps.withValue { $0.append("zero \(cards.count)") } }
            $0.deckClient.fetchTree = { tree }
            $0.deckClient.customStudy = { deck, study in
                steps.withValue { $0.append("\(deck.rawValue) \(study)") }
                return nil
            }
        } operation: {
            let store = CollectionStore(profileID: { "test" })
            return withDependencies { $0.collectionStore = store } operation: {
                DeckProgressModel(deck: DeckInfo(id: DeckID(2), name: "RL::Bandits"))
            }
        }
        await model.reset(.all, keepOrder: true, forgetMisses: true)
        #expect(steps.value == ["1 moreNew(2)", "2 moreNew(2)", "3 moreNew(1)", "zero 3"])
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
