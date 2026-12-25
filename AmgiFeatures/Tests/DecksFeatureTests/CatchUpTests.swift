//
//  CatchUpTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Synchronization
import Testing
@testable import DecksFeature

@MainActor
@Suite("Catching up")
struct CatchUpTests {
    private nonisolated static func ids(_ range: ClosedRange<Int64>) -> [CardID] { range.map { CardID($0) } }

    @Test func everyCardGetsOneDay() {
        let parts = CatchUp.parts(Self.ids(1...10), days: 4)
        #expect(parts.map(\.day) == [0, 1, 2, 3])
        #expect(parts.map(\.cards.count) == [3, 3, 3, 1])
        #expect(parts.flatMap(\.cards) == Self.ids(1...10))
        // Free days are jumped over; today is not: someone is here now.
        let days = CatchUp.parts(Self.ids(1...10), days: 4, free: [0, 1, 2, 4]).map(\.day)
        #expect(days == [0, 3, 5, 6])
        #expect(CatchUp.parts(Self.ids(1...2), days: 9).map(\.day) == [0, 1])
        #expect(CatchUp.parts([], days: 4).isEmpty)
        #expect(CatchUp.lastDay(count: 214, days: 8) == 7)
        #expect(CatchUp.lastDay(count: 214, days: 8, free: [2, 3]) == 9)
        #expect(CatchUp.lastDay(count: 0, days: 8) == 0)
    }

    @Test func whatIsForgottenFirstComesFirst() async throws {
        let changes = Mutex<[String: [CardID]]>([:])
        try await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.cardClient.search = { query in
                if query.contains("prop:r<0.5") { return Self.ids(5...5) }
                if query.contains("prop:r<0.9") { return Self.ids(4...6) }
                if query.contains("prop:r<") { return Self.ids(5...5) }
                // No memory yet: the short ones.
                if query.contains("prop:ivl<8") { return Self.ids(2...4) }
                if query.contains("prop:ivl<") { return [] }
                return Self.ids(1...6)
            }
            $0.cardClient.change = { change, cards in
                guard case .setDueDate(let day) = change else { return }
                changes.withLock { $0[day] = cards }
            }
        } operation: {
            let catchUp = CatchUp()
            let cards = try await catchUp.cards()
            #expect(cards.map(\.rawValue) == [5, 4, 6, 2, 3, 1])
            let steps = try await catchUp.spread(cards, over: 3)
            #expect(steps == 2)
        }
        // Those of today are left alone.
        let moved = changes.withLock { $0.mapValues { $0.map(\.rawValue) } }
        #expect(moved == ["1": [6, 2], "2": [3, 1]])
    }
}
