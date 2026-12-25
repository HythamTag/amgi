//
//  TimingModelTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Testing
@testable import DecksFeature

// Serialized: what is not saved is kept for the whole app.
@Suite("Timing page", .serialized)
@MainActor
struct TimingModelTests {
    private struct Update: Equatable {
        let deck: DeckID
        let preset: DeckConfigID
        let alsoInside: Bool
    }

    private struct Calls: Equatable {
        var updates: [Update] = []
        var created: [String] = []
    }

    private static let deck = DeckInfo(id: DeckID(1), name: "Robotics")

    /// A deck with one inside. Both use preset 5, `others` other decks too.
    private func model(others: Int, calls: LockIsolated<Calls>) -> TimingModel {
        let preset = DeckConfig(id: DeckConfigID(5), name: "Robotics")
        var client = DeckClient()
        client.fetchTree = {
            [DeckTreeNode(
                id: DeckID(1), name: "Robotics", fullName: "Robotics",
                children: [DeckTreeNode(id: DeckID(2), name: "Kinematics", fullName: "Robotics::Kinematics")]
            )]
        }
        client.getDeckConfig = { _ in
            var own = preset
            if let name = calls.value.created.last {
                own.id = DeckConfigID(6)
                own.name = name
            }
            return own
        }
        client.fetchDeckConfigContext = { _ in
            var context = DeckConfigsForUpdate()
            context.allConfig = [.init(config: preset, useCount: 2 + others)]
            context.fsrs = true
            return context
        }
        client.updateDeckConfig = { deck, config, alsoInside, _, _, _, _ in
            calls.withValue { $0.updates.append(Update(deck: deck, preset: config.id, alsoInside: alsoInside)) }
        }
        client.createDeckPreset = { _, _, name, _ in calls.withValue { $0.created.append(name) } }
        var stats = StatsClient()
        stats.fetchGraphs = { _, _ in GraphsSnapshot() }
        return withDependencies {
            $0.deckClient = client
            $0.statsClient = stats
        } operation: {
            let store = CollectionStore()
            return withDependencies { $0.collectionStore = store } operation: { TimingModel(deck: Self.deck) }
        }
    }

    @Test func optionsThatOnlyThisDeckUsesAreChanged() async {
        let calls = LockIsolated(Calls())
        let model = model(others: 0, calls: calls)
        await model.load()
        #expect(model.isLoaded && !model.hasChanges && model.includesSubdecks)

        model.choose(.own, exam: nil)
        #expect(model.hasChanges)
        #expect(await model.save())
        #expect(!model.hasChanges)
        #expect(calls.value == Calls(updates: [Update(deck: DeckID(1), preset: DeckConfigID(5), alsoInside: true)]))
    }

    /// Other decks must not get the times of this one.
    @Test func sharedOptionsAreCopiedFirst() async {
        let calls = LockIsolated(Calls())
        let model = model(others: 3, calls: calls)
        await model.load()
        model.choose(.own, exam: nil)
        #expect(await model.save())
        #expect(calls.value == Calls(created: ["Robotics 2"]))
    }

    @Test func aDeckAloneLeavesTheDecksInsideOut() async {
        let calls = LockIsolated(Calls())
        let model = model(others: 0, calls: calls)
        await model.load()
        model.includesSubdecks = false
        model.plan.newPerDay = 3
        #expect(await model.save())
        #expect(calls.value.created == ["Robotics 2"])
    }

    @Test func whatIsNotSavedIsStillThereLater() async {
        let calls = LockIsolated(Calls())
        let first = model(others: 0, calls: calls)
        await first.load()
        first.plan.newPerDay = 77
        first.leave()

        let second = model(others: 0, calls: calls)
        await second.load()
        #expect(second.plan.newPerDay == 77 && second.hasChanges)
        second.discard()
        #expect(!second.hasChanges)

        let third = model(others: 0, calls: calls)
        await third.load()
        #expect(!third.hasChanges)
    }
}
