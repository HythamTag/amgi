import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import PDFKit
import Testing
import Theme
import UIKit
@testable import SubjectsFeature

/// Cards know their slides, and slides know their cards.
@MainActor
@Suite("Cards and slides", .serialized)
struct LinkTests {
    private let place: Place

    private final class Place {
        let url = URL.temporaryDirectory.appending(path: "LinkTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let files: SubjectFiles
        let store: FolderStore
        let subject: Subject

        @MainActor
        init() throws {
            files = SubjectFiles(root: url.appending(path: "Subjects", directoryHint: .isDirectory))
            _ = try files.subjects()
            subject = try files.create("Animals")
            let defaults = try #require(UserDefaults(suiteName: "LinkTests.\(UUID().uuidString)"))
            store = FolderStore(files: files, recent: RecentFiles(defaults: defaults))
            store.load()
            store.change(subject) {
                $0.deckID = 1
                $0.deckName = "Animals"
            }
        }

        deinit { try? FileManager.default.removeItem(at: url) }
    }

    init() throws { place = try Place() }

    // MARK: Helpers

    /// A lecture with one text on each page.
    @discardableResult
    private func lecture(_ name: String, _ pages: [String]) throws -> SubjectFile {
        let source = place.url.appending(path: "\(name).pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: source) { context in
            for page in pages {
                context.beginPage()
                page.draw(at: CGPoint(x: 96, y: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
            }
        }
        try place.files.add(source, to: place.subject)
        return try #require(place.files.contents(of: place.subject).documents.first { $0.name == name })
    }

    private func whales() throws -> SubjectFile {
        try lecture("02 - Whales", ["Whales in general", "Humpback whales sing long songs", "Orcas hunt seals in groups"])
    }

    private nonisolated static func note(_ id: Int64, _ fields: [String], tags: String = "") -> NoteRecord {
        NoteRecord(
            id: NoteID(rawValue: id), guid: "g\(id)", mid: NotetypeID(1), mod: 0, tags: tags,
            flds: fields.joined(separator: "\u{1f}"), sfld: fields[0], csum: 0
        )
    }

    /// One card says its page, one only has words that fit, one belongs to
    /// another lecture.
    private nonisolated static let notes = [
        note(1, ["What is a whale?", "A mammal<br>Source: Lecture 02, page 1"]),
        note(2, ["Which whales sing long songs?", "Humpback whales"]),
        note(3, ["How high can a flea jump?", "Very high"]),
    ]

    private nonisolated static let decks = [
        DeckInfo(id: DeckID(1), name: "Animals"), DeckInfo(id: DeckID(2), name: "Animals::Lecture 02 - Whales"),
        DeckInfo(id: DeckID(3), name: "Animals::Lecture 03 - Fleas"), DeckInfo(id: DeckID(9), name: "Cooking"),
    ]

    private nonisolated static func deck(of note: NoteID) -> String {
        note.rawValue == 9 ? "Cooking" : note.rawValue == 3 ? decks[2].name : decks[1].name
    }

    private func withCollection<T>(_ work: () async throws -> T) async rethrows -> T {
        try await withDependencies {
            $0.deckClient.fetchAll = { Self.decks }
            $0.noteClient.searchAll = { _, _ in Self.notes }
            $0.noteClient.searchIDs = { query, _ in
                Self.notes.map(\.id).filter { query.contains(Self.deck(of: $0)) }
            }
            $0.noteClient.fetch = { id in Self.notes.first { $0.id == id } ?? Self.note(id.rawValue, ["Salt?", "Yes"]) }
            $0.cardClient.fetchByNote = { [CardRecord(id: CardID($0.rawValue), nid: $0, did: DeckID(1), mod: 0)] }
            $0.cardClient.info = { CardInfo(deck: Self.deck(of: NoteID(rawValue: $0.rawValue)), added: .distantPast) }
        } operation: {
            try await work()
        }
    }

    private func found(_ note: Int64) async throws -> CardSlide { try await place.store.slide(of: NoteID(rawValue: note)) }

    private func slide(_ file: SubjectFile, _ page: Int) -> SlidePlace { SlidePlace(subject: place.subject, file: file, page: page) }

    // MARK: Names and pages

    @Test(arguments: [
        ("05 - Policy Gradient", LectureNumber(5)), ("Lecture_07 - Fleas", LectureNumber(7)),
        ("Zoology-III-Chapter-03a-04-Questions", LectureNumber(3, letter: "a")), ("Tutorial 3", LectureNumber(kind: .exercise, 3)),
        ("Vorlesung 11", LectureNumber(11)), ("02 Solutions", LectureNumber(kind: .exercise, 2)),
    ]) func aNameSaysItsLecture(name: String, number: LectureNumber) {
        #expect(LectureNumber(name: name) == number)
    }

    @Test(arguments: ["Policy Gradient", "2026-04-12", "3.5 Whales", "Reflection 4"])
    func otherNumbersAreNoLecture(name: String) {
        #expect(LectureNumber(name: name) == nil)
    }

    @Test func aCardSaysItsPages() {
        func pages(_ text: String) -> [Int] { SlideMention.all(in: text).flatMap(\.pages).map { $0 + 1 } }
        #expect(pages("Source: Lecture 02, pages 30 and 32") == [30, 32])
        #expect(pages("Lec 03 (Prof. X) — Slides p032–p034") == [32, 33, 34])
        #expect(pages("Vorlesung 4, Folie 7") == [7])
        #expect(pages("Lecture 5. See Bishop, page 300").isEmpty)
        #expect(SlideMention.all(in: "Lecture 2, page 3; Tutorial 1, page 4").map(\.lecture.kind) == [.lecture, .exercise])
    }

    @Test func onlyTheOutermostLectureDecksCount() {
        let names = ["A", "A::Lecture 02", "A::Lecture 02::05 - Exams", "A::Extra", "A::Extra::Lecture 03", "B::Lecture 04"]
        #expect(SlideCardReader.lectureDecks(names, in: "A").map(\.deck) == ["A::Lecture 02", "A::Extra::Lecture 03"])
        #expect(SlideCardReader.lecture(of: "A::Lecture 02::05 - Exams", in: "A") == LectureNumber(2))
        #expect(SlideCardReader.lecture(of: "A", in: "A") == nil)
    }

    @Test func theLectureItselfWinsOverItsSolutions() throws {
        func file(_ name: String, _ folder: String = "") -> SubjectFile {
            SubjectFile(url: URL(filePath: "/tmp/A/\(name).pdf"), folder: folder)
        }
        let files = LectureFiles([file("02 Whales, summary"), file("02 Whales and their songs"), file("Full", "02 Whales"), file("Plan")])
        #expect(files[LectureNumber(2)]?.name == "02 Whales and their songs")
        #expect(files.number(of: file("Plan")) == nil)
    }

    @Test func rareWordsFindThePage() {
        let words = PageWords(pages: ["Whales", "Whales sing songs", "Whales hunt seals", ""])
        #expect(words.best(question: "Which whales sing?", answer: "").first?.page == 1)
        #expect(words.best(question: "What do they hunt?", answer: "seals").map(\.page) == [2])
        #expect(words.best(question: "Plankton", answer: "").isEmpty)
    }

    // MARK: Slides of a card

    @Test func aCardFindsItsSlide() async throws {
        let file = try whales()
        try await withCollection {
            let slide1 = try await found(1)
            #expect(slide1 == .page(slide(file, 0)))
            guard case .guesses(let guesses) = try await found(2) else {
                Issue.record("There should be a guess")
                return
            }
            #expect(guesses.first == slide(file, 1))
            // Its lecture is not in the folder.
            let slide2 = try await found(3)
            #expect(slide2 == .unknown(place.subject))
            let slide3 = try await found(9)
            #expect(slide3 == .noFolder)
        }
    }

    @Test func aChoiceWinsAndCanBeTakenBack() async throws {
        let file = try whales()
        try await withCollection {
            let model = CardSlideModel(store: place.store)
            await model.load(NoteID(rawValue: 1))
            #expect(model.slide == .page(slide(file, 0)))
            #expect(model.document?.mode == .read)
            model.document?.pageBecameCurrent(2)
            model.linkShownPage()
            let slide4 = try await found(1)
            #expect(slide4 == .page(slide(file, 2)))

            model.linkToNone()
            let slide5 = try await found(1)
            #expect(slide5 == .noSlide)
            await model.forgetChoice()
            #expect(model.slide == .page(slide(file, 0)))
            #expect(model.error == nil)
            // Looking beside a card does not change where the lecture opens.
            model.document?.save()
            #expect(place.files.writing(on: file, of: place.subject).loadIndex().lastPage == 0)
        }
    }

    @Test func aLinkFindsARenamedDocument() async throws {
        let file = try whales()
        let model = try place.store.open(file, of: place.subject)
        let source = model.source(page: 1)
        model.save()
        try place.files.changeLink(of: NoteID(rawValue: 2), in: place.subject, to: .slide(source))
        let renamed = try place.files.rename(file, to: "Big Animals", of: place.subject)
        // Another document takes the old name.
        try whales()
        let found = place.files.chosenSlide(of: NoteID(rawValue: 2), in: place.store.subjects)
        #expect(found == .page(slide(renamed, 1)))
    }

    // MARK: Cards of a slide

    @Test func aDocumentKnowsItsCards() async throws {
        let model = try place.store.open(try whales(), of: place.subject)
        let cards = try #require(model.cards)
        await withCollection {
            await cards.load(for: model)
            #expect(cards.pages == [0: [NoteID(rawValue: 1)]])
            #expect(cards.guesses.isEmpty)
            await cards.guess(for: model)
            #expect(cards.guesses.mapValues { $0.map(\.id) } == [1: [NoteID(rawValue: 2)]])

            await cards.link(NoteID(rawValue: 2), to: 2, in: model)
            #expect(cards.pages[2] == [NoteID(rawValue: 2)])
            #expect(cards.guesses.isEmpty)
            await cards.link(NoteID(rawValue: 1), to: nil, in: model)
            #expect(cards.pages[0] == nil)
            #expect(cards.error == nil)
        }
    }

    @Test func aNotebookKeepsItsCardsWhenPagesMove() async throws {
        let model = try place.store.open(try place.files.createNotebook("Mine", in: place.subject), of: place.subject)
        let cards = try #require(model.cards)
        model.addPage(after: 0)
        await withCollection {
            await cards.load(for: model)
            await cards.link(NoteID(rawValue: 3), to: 1, in: model)
            #expect(cards.pages == [1: [NoteID(rawValue: 3)]])
            model.addPage(after: 0)
            await cards.load(for: model)
            #expect(cards.pages == [2: [NoteID(rawValue: 3)]])
        }
    }

    @Test func theWholeFolderCanBeLinkedAtOnce() async throws {
        let file = try whales()
        let model = CardsAndSlidesModel(subject: place.subject, store: place.store)
        await withCollection {
            await model.load()
            #expect(model.error == nil)
            #expect(model.total == 3)
            #expect(model.linked == 1)
            #expect(model.lost == 1)
            #expect(model.lectures.map(\.file) == [file])
            #expect(model.lectures.first?.guesses.map(\.page) == [1])
            #expect(model.clear == 1)
            model.linkClearOnes()
            #expect(model.linked == 2)
            #expect(model.lectures.isEmpty)
            #expect(place.files.chosenSlide(of: NoteID(rawValue: 2), in: place.store.subjects) == .page(slide(file, 1)))
            await model.load()
            #expect(model.linked == 2)
        }
    }

    @Test func oldAndBrokenLinksStayReadable() throws {
        let empty = try JSONDecoder().decode(CardLinks.self, from: Data("{}".utf8))
        #expect(empty == CardLinks())
        let broken = Data(#"{"links":[{"note":5},{"other":1}]}"#.utf8)
        let readable = try JSONDecoder().decode(CardLinks.self, from: broken)
        #expect(readable.all == [NoteID(rawValue: 5): .noSlide])
    }
}
