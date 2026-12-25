//
//  BrowseGroupTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import Testing
@testable import BrowseFeature

@Suite("Browse groups")
@MainActor
struct BrowseGroupTests {
    private let robotics = DeckInfo(id: DeckID(1), name: "Robotics")
    private let motion = DeckInfo(id: DeckID(2), name: "Robotics::Kinematics::Motion")
    private let session = DeckInfo(id: DeckID(3), name: "Session", isFiltered: true)

    private func notes(_ ids: Int64...) -> [NoteID] { ids.map { NoteID($0) } }

    @Test func aNoteStandsInOneGroupInTheOrderOfTheList() {
        let groups = NoteGroup.make(
            [(robotics, notes(1, 2, 3)), (motion, notes(3, 4)), (session, [])],
            order: notes(4, 3, 2, 1), due: Set(notes(2, 4))
        )
        #expect(groups.map(\.noteIDs) == [notes(3, 2, 1), notes(4)])
        #expect(groups.map(\.today) == [1, 1])
    }

    @Test func noNoteIsMissing() {
        let rest = DeckInfo(id: DeckID(0), name: "Other")
        let found = [(deck: robotics, notes: notes(1, 9))]
        let groups = NoteGroup.make(found, order: notes(1, 2, 3), due: [], rest: rest)
        #expect(groups.map(\.noteIDs) == [notes(1), notes(2, 3)])
        #expect(NoteGroup.make(found, order: notes(1, 2, 3), due: []).map(\.noteIDs) == [notes(1)])
    }

    @Test func aGroupIsNamedWithoutTheDeckThatIsShown() {
        let group = NoteGroup(deck: motion, noteIDs: notes(1), today: 0)
        #expect(group.title == "Motion")
        #expect(group.parents(below: nil) == "Robotics › Kinematics")
        #expect(group.parents(below: robotics) == "Kinematics")
        #expect(NoteGroup(deck: robotics, noteIDs: [], today: 0).parents(below: nil) == nil)
    }

    @Test func groupsAndCountsUseTheSameSearch() async {
        let queries = LockIsolated<[String]>([])
        let decks = [robotics, motion, session]
        await withDependencies {
            $0.deckClient.fetchAll = { decks }
            $0.tagClient.getAllTags = { [] }
            $0.cardClient.hasUndoableAction = { false }
            $0.noteClient.searchIDs = { query, _ in
                queries.withValue { $0.append(query) }
                if query.contains("is:due") { return [NoteID(2)] }
                if query.contains("did:1") { return [NoteID(1)] }
                if query.contains("did:2") { return [NoteID(2)] }
                return [NoteID(1), NoteID(2)]
            }
        } operation: {
            let model = BrowseModel()
            await model.loadContext()
            model.searchText = "a or b"
            await model.performSearch(debounce: .zero)
            queries.setValue([])
            await model.loadGroups()

            #expect(model.groups.map(\.id) == [DeckID(1), DeckID(2)], "a filtered deck is no place for a card")
            #expect(model.groups.map(\.today) == [0, 1])
            #expect(model.counts == [nil: 2, .due: 1, .missed: 2, .new: 2])
            #expect(queries.value.allSatisfy { $0.hasSuffix("(a or b)") }, "\(queries.value)")
        }
    }

    @Test func manyCardsOpenAsATableOfContents() async {
        let decks = [robotics, motion]
        await withDependencies {
            $0.deckClient.fetchAll = { decks }
            $0.tagClient.getAllTags = { [] }
            $0.cardClient.hasUndoableAction = { false }
            $0.noteClient.searchIDs = { query, _ in
                let all = (1...100).map { NoteID($0) }
                return query.contains("did:1") ? Array(all.prefix(50)) : query.contains("did:2") ? Array(all.suffix(50)) : all
            }
        } operation: {
            let model = BrowseModel()
            await model.loadContext()
            await model.performSearch(debounce: .zero)
            await model.loadGroups()
            #expect(model.groups.count == 2)
            #expect(model.groups.allSatisfy { !model.isOpen($0) })
            model.toggle(model.groups[1])
            #expect(model.groups.map(model.isOpen) == [false, true])
        }
    }

    // MARK: Status

    private func date(_ day: Int, _ month: Int = 1, year: Int = 2027) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 9)))
    }

    private func info(due: Date?, days: Int = 1, misses: Int = 0) -> CardInfo {
        CardInfo(deck: "A", added: .distantPast, due: due, intervalDays: days, lapses: misses)
    }

    @Test func theFirstCardThatComesSpeaksForTheNote() throws {
        let now = try date(4)
        let cards = [info(due: nil), info(due: try date(9), days: 30), info(due: try date(5), days: 2)]
        let status = try #require(CardStatus.first(of: cards))
        #expect(status.level == .learning && status.due == cards[2].due)
        #expect(status.text(isPaused: false, now: now) == "Comes back tomorrow")
        #expect(status.text(isPaused: true, now: now) == "Paused")
        #expect(CardStatus.first(of: []) == nil)
    }

    @Test func levels() throws {
        #expect(CardStatus(info(due: nil)).level == .new)
        #expect(CardStatus(info(due: try date(9), days: 21)).level == .known)
        #expect(CardStatus(info(due: try date(9), days: 21, misses: 4)).level == .missed)
        #expect(CardStatus(info(due: try date(9), days: 20, misses: 3)).level == .learning)
    }

    @Test func aLateCardComesToday() throws {
        let status = CardStatus(info(due: try date(1), misses: 5))
        #expect(status.text(isPaused: false, now: try date(4)) == "Today, missed 5 times")
        #expect(CardStatus(info(due: nil)).text(isPaused: false, now: try date(4)) == "New")
    }
}
