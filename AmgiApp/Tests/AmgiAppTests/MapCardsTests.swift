//
//  MapCardsTests.swift
//  AmgiAppTests
//

import AnkiClients
import AnkiKit
import CoreGraphics
import Dependencies
import Foundation
import Testing
@testable import SubjectsFeature

@Suite("Many boxes of a map become cards")
@MainActor
struct MapCardsTests {
    /// Plays the collection.
    private final class Desk: @unchecked Sendable {
        private let lock = NSLock()
        private var cards: [(fields: [String], deck: DeckID)] = []
        private var gone: [NoteID] = []
        /// This one can't be written.
        let fails: Int?

        init(fails: Int? = nil) { self.fails = fails }

        var all: [(fields: [String], deck: DeckID)] { lock.withLock { cards } }
        var deleted: [NoteID] { lock.withLock { gone } }

        func add(_ fields: [String], _ deck: DeckID) throws -> NoteID {
            try lock.withLock {
                if cards.count == fails { throw NoRoom() }
                cards.append((fields, deck))
                return NoteID(rawValue: Int64(cards.count))
            }
        }

        func delete(_ notes: [NoteID]) { lock.withLock { gone += notes } }
    }

    private struct NoRoom: Error {}

    private let files: SubjectFiles
    private let subject: Subject
    private let file: SubjectFile
    private let value = MapBox(title: "Value"), first = MapBox(title: "Definition"), second = MapBox(title: "Definition")
    private let types = MapBox(title: "Types")

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "map-cards-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Learning")
        var one = first, two = second, value = value
        one.parts = [MapPart(.words(TypedText(plain: "Expected return")))]
        two.parts = [MapPart(.words(TypedText(plain: "Rule for an action")))]
        value.cards = [99]
        let policy = MapBox(title: "Policy"), types = types, boxes = (value, one, two)
        file = try files.createMap("Basics", in: subject) { map in
            map.add(boxes.0, under: map.middle.id)
            map.add(boxes.1, under: boxes.0.id)
            map.add(policy, under: map.middle.id)
            map.add(boxes.2, under: policy.id)
            map.add(types, under: map.middle.id)
            for name in ["Model-free", "Model-based"] { map.add(MapBox(title: name), under: types.id) }
        }
    }

    private func document() -> DocumentModel { DocumentModel(file: file, folder: files.writing(on: file, of: subject)) }

    private func maker(_ drafts: [MapDraft], _ desk: Desk) -> MapCardsModel {
        withDependencies {
            $0.deckClient.fetchAll = { [DeckInfo(id: DeckID(1), name: "Default"), DeckInfo(id: DeckID(7), name: "RL")] }
            $0.cardWriter.add = { fields, deck in try desk.add(fields, deck) }
            $0.noteClient.deleteMany = { desk.delete($0) }
        } operation: {
            MapCardsModel(drafts, deckID: DeckID(7), folder: files.writing(on: file, of: subject).url)
        }
    }

    @Test func boxesWithANameAndSomethingInThemCanBeCards() throws {
        let model = document(), map = try #require(model.map)
        let drafts = map.map.drafts()
        // The middle holds three boxes, "Value" has a card already.
        #expect(drafts.map(\.question) == ["Basics", "Value: Definition", "Policy: Definition", "Types"])
        #expect(drafts.map(\.isList) == [true, false, false, true])
        #expect(drafts[1].words == "Expected return")
        #expect(drafts[3].words == "• Model-free\n• Model-based")
        #expect(map.map.drafts(in: [second.id]).map(\.id) == [second.id])
        #expect(map.map.drafts(in: [value.id]).isEmpty)
    }

    @Test func nothingToAskIsNoCard() {
        var map = MindMap(title: "", center: .zero)
        var empty = MapBox(title: "Return")
        empty.parts = [MapPart(.words(TypedText(plain: " ")))]
        map.add(empty, under: map.middle.id)
        map.add(MapBox(title: "Reward"), under: map.middle.id)
        #expect(map.drafts().isEmpty)
    }

    /// A box can do without a name. Then the box above it asks.
    @Test func aBoxWithoutANameAsksWithTheOneAbove() {
        var map = MindMap(title: "", center: .zero), one = MapBox(title: ""), two = MapBox(title: "")
        one.parts = [MapPart(.words(TypedText(plain: "Sums up all rewards")))]
        two.parts = [MapPart(.words(TypedText(plain: "Later rewards count less")))]
        let above = MapBox(title: "Return")
        map.add(above, under: map.middle.id)
        map.add(one, under: above.id)
        #expect(map.drafts(in: [one.id]).map(\.question) == ["Return"])
        map.add(two, under: above.id)
        #expect(map.drafts(in: [one.id, two.id]).map(\.question) == ["Return: point 1 of 2", "Return: point 2 of 2"])
        #expect(map[one.id]?.shownName == "Sums up all rewards")
        // Below a box without a name there is no question.
        var three = MapBox(title: "")
        three.parts = one.parts
        map.add(three, under: two.id)
        #expect(map.drafts(in: [three.id]).isEmpty)
    }

    @Test func aSingleBoxCardUsesTheSameQuestionAndAnswerAsMapCards() throws {
        var map = MindMap(title: "", center: .zero), box = MapBox(title: "")
        box.parts = [
            MapPart(.words(TypedText(plain: "A converted line"))),
            MapPart(.words(TypedText(plain: "Another converted line"))),
        ]
        let parent = map.add(MapBox(title: "Definition"), under: map.middle.id)
        let id = map.add(box, under: parent)
        let draft = try #require(map.drafts(in: [id]).first)
        let maker = CardMakerModel(deckID: nil, draft: draft, folder: files.writing(on: file, of: subject).url)

        #expect(maker.questionText == "Definition")
        #expect(maker.answerText == "A converted line\nAnother converted line")
        #expect(maker.hasAnswer)
    }

    @Test func theFirstLineCanBeTheNameAndBack() {
        var map = MindMap(title: "", center: .zero), box = MapBox(title: "")
        box.parts = [MapPart(.words(TypedText(plain: "Return\nAll rewards")))]
        map.add(box, under: map.middle.id)
        #expect(map[box.id]?.lineForName == "Return")
        map.change(box.id) { $0.nameByFirstLine() }
        #expect(map[box.id]?.title == "Return")
        #expect(map[box.id]?.parts.map(\.words) == ["All rewards"])
        map.change(box.id) { $0.putNameIntoText() }
        #expect(map[box.id]?.title.isEmpty == true)
        #expect(map[box.id]?.parts.map(\.words) == ["Return\nAll rewards"])
        // With only one line nothing is left below the name.
        map.change(box.id) { $0.parts = [MapPart(.words(TypedText(plain: "Return")))] }
        map.change(box.id) { $0.nameByFirstLine() }
        #expect(map[box.id]?.parts.isEmpty == true)
        map.change(box.id) { $0.putNameIntoText() }
        #expect(map[box.id]?.parts.map(\.words) == ["Return"])
    }

    @Test func allOfThemAreSavedInOneGo() async {
        let desk = Desk(), drafts = document().map?.map.drafts() ?? []
        let maker = maker(drafts, desk)
        // Lists of names wait until someone wants them.
        #expect(maker.count == 2)
        #expect(!maker.canSave)
        await maker.load()
        maker.toggle(types.id)
        #expect(await maker.save())
        #expect(desk.all.map(\.fields) == [
            ["Value: Definition", "Expected return"], ["Policy: Definition", "Rule for an action"], ["Types", "• Model-free<br>• Model-based"],
        ])
        #expect(desk.all.allSatisfy { $0.deck == DeckID(7) })
        #expect(maker.saved.count == 3)
    }

    /// The first card stays, and the next try does not make it twice.
    @Test func afterAnErrorNoCardComesTwice() async {
        let desk = Desk(fails: 1)
        let maker = maker(document().map?.map.drafts() ?? [], desk)
        await maker.load()
        #expect(await !maker.save())
        #expect(maker.saved.count == 1)
        #expect(maker.error != nil)
        #expect(await !maker.save())
        #expect(desk.all.count == 1)
    }

    @Test func theBoxesHoldTheirCardsUntilTheyAreTakenBack() async throws {
        let desk = Desk(), model = document(), map = try #require(model.map)
        let cards = withDependencies {
            $0.noteClient.deleteMany = { desk.delete($0) }
        } operation: {
            DocumentCards(files: files, subject: subject, settings: SubjectSettings())
        }
        let saved = [first.id: SavedCard(note: NoteID(41), pictures: []), second.id: SavedCard(note: NoteID(42), pictures: [])]
        await cards.put(saved.mapValues(\.note), into: map, of: model)
        #expect(map.map[first.id]?.cards == [41])
        #expect(map.map.drafts().map(\.question) == ["Basics", "Types"])
        #expect(files.links(of: subject)[NoteID(42)] != nil)
        await cards.takeBack(Array(saved.values), from: map, of: model)
        #expect(Set(desk.deleted) == [NoteID(41), NoteID(42)])
        #expect(map.map[first.id]?.cards == [])
        #expect(map.map[value.id]?.cards == [99])
        #expect(files.links(of: subject)[NoteID(42)] == nil)
    }
}
