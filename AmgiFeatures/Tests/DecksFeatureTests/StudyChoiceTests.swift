//
//  StudyChoiceTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Testing
@testable import DecksFeature

@Suite("Choosing what to study")
@MainActor
struct StudyChoiceTests {
    private func model(rounds: LockIsolated<[StudyRound]> = LockIsolated([]), finds: @escaping @Sendable (String) -> Int = { _ in 30 }) -> StudyChoiceModel {
        func deck(_ id: Int64, _ name: String, _ children: [DeckTreeNode] = []) -> DeckTreeNode {
            DeckTreeNode(id: DeckID(id), name: name.components(separatedBy: "::").last ?? name, fullName: name, children: children)
        }
        let tree = [deck(1, "RL", [deck(2, "RL::Bandits"), deck(3, "RL::Models"), deck(4, "RL::Policies")])]
        return withDependencies {
            $0.cardClient.search = { query in (0..<finds(query)).map { CardID(Int64($0)) } }
            $0.deckClient.fetchTree = { tree }
            $0.deckClient.startRound = { round in
                rounds.withValue { $0.append(round) }
                return DeckID(9)
            }
        } operation: {
            let store = CollectionStore(profileID: { "test" })
            return withDependencies { $0.collectionStore = store } operation: { StudyChoiceModel(deck: DeckInfo(id: DeckID(1), name: "RL")) }
        }
    }

    @Test func noChapterIsTheWholeDeck() async throws {
        let model = model()
        await model.loadParts()
        #expect(model.parts.map(\.title) == ["Bandits", "Models", "Policies"])
        #expect(model.search(.all) == "\(DeckSearch.term("RL")) -is:suspended -is:buried -deck:filtered")
        let bandits = try #require(model.parts.first), models = model.parts[1], policies = model.parts[2]
        model.toggle(bandits)
        #expect(model.search(.new) == "\(DeckSearch.term("RL::Bandits")) is:new -is:suspended -is:buried -deck:filtered")
        model.toggle(models)
        #expect(model.search(.all).hasPrefix("(\(DeckSearch.term("RL::Bandits")) or \(DeckSearch.term("RL::Models"))) -is"))
        // All of them are the whole deck again.
        model.toggle(policies)
        #expect(model.chosen.isEmpty)
    }

    @Test func theNumberIsWhatWillCome() async {
        let model = model { $0.contains("is:new") ? 12 : 30 }
        await model.countAll()
        #expect(model.count == 30)
        model.limit = 20
        #expect(model.count == 20)
        model.kind = .new
        #expect(model.count == 12)
    }

    @Test func aRoundHasWhatWasChosen() async {
        let rounds = LockIsolated<[StudyRound]>([])
        let model = model(rounds: rounds)
        model.limit = 20
        model.order = .mixed
        model.onlyPractises = true
        #expect(await model.start() == DeckID(9))
        let round = StudyRound(cards: (0..<30).map { CardID(Int64($0)) }, limit: 20, order: .mixed, counts: false)
        #expect(rounds.value == [round] && !model.isWorking && model.error == nil)
    }

    /// 30 cards, and 12 of them were studied before.
    @Test(arguments: [(10, 12, Int?.some(10)), (20, 20, nil), (40, 30, 40)])
    func theWeakestComeFirstAndNewOnesFillUp(most: Int, cards: Int, limit: Int?) async throws {
        let rounds = LockIsolated<[StudyRound]>([])
        let model = model(rounds: rounds) { $0.contains("-is:new") ? 12 : 30 }
        model.limit = most
        model.order = .weakest
        #expect(await model.start() == DeckID(9))
        let round = try #require(rounds.value.first)
        #expect(round.order == .weakest && round.counts)
        #expect(round.cards == (0..<cards).map { CardID(Int64($0)) })
        #expect(round.limit == limit)
    }

    @Test func nothingFoundStartsNothing() async {
        let model = model { _ in 0 }
        #expect(await model.start() == nil && model.error == nil)
    }
}
