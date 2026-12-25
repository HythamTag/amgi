//
//  AfterExamTests.swift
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
@Suite("Around an exam")
struct AfterExamTests {
    private nonisolated static func ids(_ range: ClosedRange<Int64>) -> [CardID] { range.map { CardID($0) } }
    private let deck = DeckInfo(id: DeckID(7), name: "Robotics")

    @Test func theLastLookIsShortAndBeginsWithTheShakiest() async throws {
        try await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.cardClient.search = { query in
                if query.contains("prop:r<0.7") { return Self.ids(90...91) }
                if query.contains("prop:r<") { return Self.ids(89...95) }
                return query.contains("-is:new") && query.contains("Robotics") ? Self.ids(1...100) : []
            }
        } operation: {
            let cards = try await AfterExam().weakest(of: deck, limit: 10).map(\.rawValue)
            #expect(cards == [90, 91, 89, 92, 93, 94, 95, 1, 2, 3])
        }
    }

    @Test func onlyCardsThatCameBeforeComeBack() async throws {
        let changes = Mutex<[(CardChange, [CardID])]>([])
        try await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.cardClient.search = { query in
                if query.contains("-is:suspended"), !query.contains("prop:due") { return Self.ids(1...5) }
                if query.contains("prop:due<0") { return query.contains("prop:") && query.contains("prop:r") ? [] : Self.ids(1...2) }
                // Card 9 was paused by hand before.
                return Self.ids(3...5) + Self.ids(9...9)
            }
            $0.cardClient.change = { change, cards in changes.withLock { $0.append((change, cards)) } }
        } operation: {
            let away = try await AfterExam().putAway(deck)
            #expect(away == Self.ids(1...5))
            try await AfterExam().bringBack(away, of: deck)
        }
        let done = changes.withLock { $0 }
        #expect(done.first?.0 == .suspend)
        let back = done.first { $0.0 == .unsuspend }?.1
        #expect(back == Self.ids(3...5))
        // Two cards that waited fit into today.
        #expect(done.count == 2)
    }

    @Test func manyWaitingCardsTakeSomeDays() {
        #expect(AfterExam.days(for: 0) == 1)
        #expect(AfterExam.days(for: 30) == 1)
        #expect(AfterExam.days(for: 31) == 2)
        #expect(AfterExam.days(for: 300) == 10)
    }
}
