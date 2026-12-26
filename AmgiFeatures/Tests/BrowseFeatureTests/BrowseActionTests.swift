//
//  BrowseActionTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import Testing
@testable import BrowseFeature

@Suite("Browse actions")
@MainActor
struct BrowseActionTests {
    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String] = []
        func add(_ entry: String) { lock.withLock { entries.append(entry) } }
        var all: [String] { lock.withLock { entries } }
    }

    @Test func cardChangesReachEveryCardInOneStep() async {
        let calls = Recorder()
        let store = CollectionStore(profileID: { "test" })
        await withDependencies {
            $0.collectionStore = store
            $0.cardClient.cardIDsOfNotes = { notes in
                notes.sorted { $0.rawValue < $1.rawValue }
                    .flatMap { [CardID($0.rawValue * 10), CardID($0.rawValue * 10 + 1)] }
            }
            $0.cardClient.change = { change, cards in calls.add("\(change) \(cards.map(\.rawValue))") }
        } operation: {
            let model = BrowseModel()
            await model.perform(.cards(.unsuspend), on: [NoteID(1), NoteID(2)])
        }
        #expect(calls.all == ["unsuspend [10, 11, 20, 21]"])
        #expect(store.generation == 1, "due counts elsewhere have to follow")
    }

    @Test func aFailedChangeIsReportedAndRefreshesNothing() async {
        struct Boom: LocalizedError { var errorDescription: String? { "boom" } }
        let store = CollectionStore(profileID: { "test" })
        await withDependencies {
            $0.collectionStore = store
            $0.noteClient.deleteMany = { _ in throw Boom() }
        } operation: {
            let model = BrowseModel()
            await model.perform(.delete, on: [NoteID(1)])
            #expect(model.errorMessage == "boom")
        }
        #expect(store.generation == 0)
    }

    @Test func filtersAreEscapedAndKeepAnOrSearchInside() {
        let model = BrowseModel()
        model.activeDeck = DeckInfo(id: DeckID(1), name: "A_B::\"C\"")
        model.activeTag = "exam_1"
        model.activeState = .suspended
        model.searchText = "cat or dog"
        #expect(model.searchQuery == #"deck:"A\_B::\"C\"" tag:"exam\_1" is:suspended (cat or dog)"#)

        model.clearFilters()
        #expect(model.searchQuery == "cat or dog")
    }

    @Test func rowsShowTextInsteadOfMarkup() {
        func summary(_ fields: String..., tags: String = "") -> NoteSummary {
            NoteSummary(
                NoteRecord(id: NoteID(1), guid: "g", mid: NotetypeID(1), mod: 0, tags: tags,
                           flds: fields.joined(separator: "\u{1f}"), sfld: "", csum: 0)
            )
        }
        let plain = summary("<div>What is<br>a <b>GNN</b>?</div>", "A &lt;graph&gt; network", tags: " marked ")
        #expect(plain.title == "What is a GNN ?" || plain.title == "What is a GNN?")
        #expect(plain.isMarked)

        #expect(summary("The {{c1::mitochondria::organelle}} is").title == "The mitochondria is")
        #expect(summary("<img src=\"a.png\">", "Answer").title == "Answer")
        #expect(summary(#"<p class="rl-source"><b>L05-U-078</b></p><p>Write \(r_{t+1} < 2\).</p>"#).title == "Write rₜ₊₁ < 2.")
        #expect(summary(#"<p class="source">Only this</p>"#).title == "Only this")
    }
}
