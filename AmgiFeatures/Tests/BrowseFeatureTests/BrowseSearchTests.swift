//
//  BrowseSearchTests.swift
//  BrowseFeatureTests
//
//  Created by Vladimir Gusev on 15.08.2026.
//

import AnkiClients
import AnkiKit
import AnkiServices
import AppShared
import Dependencies
import Testing
import Foundation
@testable import BrowseFeature

/// `performSearch` is driven from `.task(id: model.searchKey)`, so it gets
/// cancelled and restarted on every keystroke. These tests pin the two
/// cancellation points that make that safe — without them, typing issued one
/// racing backend search per character and the list showed whichever returned
/// last rather than the one the user typed.
@Suite("BrowseModel search")
@MainActor
struct BrowseSearchTests {

    /// Counts backend hits across concurrent callers.
    private final class CallLog: @unchecked Sendable {
        private let lock = NSLock()
        private var queries: [String] = []

        func record(_ query: String) {
            lock.lock()
            defer { lock.unlock() }
            queries.append(query)
        }

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return queries
        }
    }

    // MARK: searchQuery

    @Test("searchQuery folds text, deck, and tag into one key")
    func searchQueryFoldsAllFilters() {
        let model = BrowseModel()
        #expect(model.searchQuery.isEmpty)

        model.searchText = "kanji"
        #expect(model.searchQuery == "kanji")

        model.activeTag = "verb"
        #expect(model.searchQuery == "tag:\"verb\" (kanji)")
    }

    // MARK: Debounce

    @Test("a search cancelled during the debounce never reaches the backend")
    func cancelledDuringDebounceNeverSearches() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.searchIDs = { query, _ in
                log.record(query)
                return []
            }
        } operation: {
            let model = BrowseModel()
            model.searchText = "abc"

            let task = Task { await model.performSearch() }
            task.cancel()
            await task.value

            #expect(log.all.isEmpty, "cancelled before the debounce elapsed, so no query should have been issued")
        }
    }

    @Test("with the debounce waived the search runs immediately")
    func waivedDebounceSearchesImmediately() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.searchIDs = { query, _ in
                log.record(query)
                return [NoteID(1)]
            }
        } operation: {
            let model = BrowseModel()
            model.searchText = "abc"
            await model.performSearch(debounce: .zero)

            #expect(log.all == ["abc"])
            #expect(model.noteIDs == [NoteID(1)])
            #expect(!model.isLoading)
        }
    }

    // MARK: Stale results

    @Test("a search cancelled mid-flight does not write its results")
    func cancelledMidFlightDoesNotWriteResults() async {
        await withDependencies {
            $0.noteClient.searchIDs = { _, _ in
                // Long enough that the cancellation below lands while this is
                // still in flight. Cancellation is not observed here, so the
                // call returns normally and only the post-await guard can stop
                // the write.
                try? await Task.sleep(for: .milliseconds(200))
                return [NoteID(99)]
            }
        } operation: {
            let model = BrowseModel()
            model.searchText = "abc"

            let task = Task { await model.performSearch(debounce: .zero) }
            try? await Task.sleep(for: .milliseconds(50))
            task.cancel()
            await task.value

            #expect(model.noteIDs.isEmpty, "a superseded search must not overwrite the list")
            #expect(model.revision == 0)
        }
    }

    // MARK: Failure surfacing

    @Test("a failed search is distinguishable from an empty one")
    func failedSearchIsDistinguishable() async {
        struct Boom: Error {}

        await withDependencies {
            $0.noteClient.searchIDs = { _, _ in throw Boom() }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)

            #expect(model.noteIDs.isEmpty)
            #expect(model.searchFailed)
        }

        await withDependencies {
            $0.noteClient.searchIDs = { _, _ in [] }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)

            #expect(model.noteIDs.isEmpty)
            #expect(!model.searchFailed, "an empty result set is not a failure")
        }
    }

    @Test("a successful search clears a previous failure")
    func successClearsPreviousFailure() async {
        struct Boom: Error {}

        let shouldThrow = CallLog()
        await withDependencies {
            $0.noteClient.searchIDs = { query, _ in
                shouldThrow.record(query)
                if shouldThrow.all.count == 1 { throw Boom() }
                return [NoteID(1)]
            }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)
            #expect(model.searchFailed)

            await model.performSearch(debounce: .zero)
            #expect(!model.searchFailed)
            #expect(model.noteIDs == [NoteID(1)])
        }
    }

    // MARK: Order and size

    @Test("the list keeps every match in the engine's order")
    func keepsEveryMatchInEngineOrder() async {
        let matches = (1...6000).reversed().map { NoteID(Int64($0)) }
        await withDependencies {
            $0.noteClient.searchIDs = { _, order in order == .created ? matches : [] }
        } operation: {
            let model = BrowseModel()
            await model.performSearch(debounce: .zero)
            #expect(model.noteIDs == matches)

            model.sortOrder = .sortField
            await model.performSearch(debounce: .zero)
            #expect(model.noteIDs.isEmpty, "a new order asks the engine again")
        }
    }

    @Test("new cards have no date, so they come after the others")
    func newCardsComeLastByDate() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.searchIDs = { query, order in
                log.record(query)
                return query.hasSuffix("is:new") ? [NoteID(1), NoteID(3)] : [1, 2, 3, 4].map { NoteID($0) }
            }
        } operation: {
            let model = BrowseModel()
            model.sortOrder = .due
            await model.performSearch(debounce: .zero)
            #expect(model.noteIDs == [2, 4, 1, 3].map { NoteID($0) })
            #expect(log.all == ["", "(deck:*) is:new"])

            model.sortOrder = .lapses
            await model.performSearch(debounce: .zero)
            #expect(model.noteIDs == [1, 2, 3, 4].map { NoteID($0) }, "as the engine sorts it")
        }
    }

    // MARK: Study round

    @Test("chosen cards become a study round")
    func studyStartsARound() async {
        await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.cardClient.cardIDsOfNotes = { notes in notes.map { CardID($0.rawValue * 10) } }
            $0.deckClient.startRound = { round in
                #expect(round == StudyRound(cards: [CardID(20)]))
                return DeckID(9)
            }
        } operation: {
            let model = BrowseModel()
            let before = model.generation
            #expect(await model.study([NoteID(2)]) == DeckID(9))
            #expect(model.errorMessage == nil && model.generation != before)
        }
    }

    @Test("paused cards can't be studied, and the reason is shown")
    func studyShowsWhyItFailed() async {
        await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.cardClient.cardIDsOfNotes = { _ in [CardID(1)] }
            $0.deckClient.startRound = { _ in throw CancellationError() }
        } operation: {
            let model = BrowseModel()
            #expect(await model.study([NoteID(2)]) == nil)
            #expect(model.errorMessage != nil)
        }
    }

    // MARK: Initial load

    @Test("loading the filters does not search — the keyed task owns that")
    func loadContextDoesNotSearch() async {
        let log = CallLog()
        await withDependencies {
            $0.noteClient.searchIDs = { query, _ in
                log.record(query)
                return []
            }
            $0.deckClient.fetchAll = { [] }
            $0.tagClient.getAllTags = { [] }
            $0.cardClient.hasUndoableAction = { false }
        } operation: {
            let model = BrowseModel()
            await model.loadContext()

            #expect(!log.all.contains(""), "searching here too would issue the first query twice")
        }
    }
}
