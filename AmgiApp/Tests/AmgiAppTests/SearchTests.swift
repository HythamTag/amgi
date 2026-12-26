import AnkiKit
import CoreGraphics
import Foundation
import Handwriting
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SubjectsFeature

@Suite("Searching everything", .serialized)
@MainActor
struct SearchTests {
    private let root = URL.temporaryDirectory.appending(path: "search-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let files: SubjectFiles
    private let subject: Subject

    init() throws {
        files = SubjectFiles(root: root.appending(path: "Subjects", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func makePDF(_ words: [String], at url: URL) throws {
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: url) { context in
            for text in words {
                context.beginPage()
                text.draw(at: CGPoint(x: 96, y: 270), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
            }
        }
    }

    // MARK: Words

    @Test func wordsAreFoundInAnyOrderAndCase() throws {
        let query = try #require(SearchQuery("GRADIENT policy")), text = SearchText("The policy gradient theorem")
        #expect(query.score(text) != nil)
        #expect(query.score(SearchText("The policy")) == nil)
        #expect(query.ranges(in: text.shown).map { String(text.shown[$0]) } == ["policy", "gradient"])
        #expect(SearchQuery("   ") == nil)
    }

    /// "robotics" is the deck, not everything inside it.
    @Test func foldersAndDecksAreFoundByName() throws {
        let decks = ["02_Robotics_3", "02_Robotics_3::Exam Questions", "02_Robotics_3::Motion Planning", "French::Exam"]
            .enumerated().map { DeckInfo(id: DeckID(Int64($0.offset + 1)), name: $0.element) }
        func names(_ words: String) throws -> [String] {
            try #require(SearchQuery(words)).shelves(folders: [subject], decks: decks).map {
                switch $0 {
                case .folder(let folder): folder.name
                case .deck(let deck): deck.title
                }
            }
        }
        #expect(try names("robot") == ["Robots", "02 Robotics 3"])
        #expect(try names("robotics exam") == ["Exam Questions"])
        #expect(try names("exam") == ["Exam", "Exam Questions"])
        #expect(try names("planning robotics") == ["Motion Planning"])
        #expect(try names("kernel").isEmpty)
    }

    @Test func aNumberIsAWholeWord() throws {
        let query = try #require(SearchQuery("slide 4"))
        #expect(query.score(SearchText("Slide 4")) != nil)
        #expect(query.score(SearchText("Slide 14")) == nil)
    }

    @Test func aWordWithAMistakeGetsAnOffer() throws {
        let query = try #require(SearchQuery("kallman"))
        #expect(query.corrected(with: ["kalman": 4, "filter": 9]) == "kalman")
        #expect(query.corrected(with: ["filter": 9]) == nil)
    }

    // MARK: Files

    @Test func slidesAreReadOnceAndAgainAfterAChange() async throws {
        let index = SearchIndex(folder: root.appending(path: "Cache", directoryHint: .isDirectory)), url = root.appending(path: "Lecture.pdf")
        try makePDF(["Policy gradient", "Baseline"], at: url)
        let first = await index.pages(of: url, name: "Lecture")
        #expect(first.count == 2)
        #expect(first.last?.shown.contains("Baseline") == true)
        // Another one with the same folder reads what the first one kept.
        let kept = await SearchIndex(folder: root.appending(path: "Cache", directoryHint: .isDirectory)).pages(of: url, name: "Lecture")
        #expect(kept.map(\.shown) == first.map(\.shown))
        try makePDF(["Actor and critic, with more words than before"], at: url)
        let new = await index.pages(of: url, name: "Lecture")
        #expect(new.count == 1)
        #expect(new.first?.shown.contains("critic") == true)
    }

    @Test func whatIsOnAMapLeadsToItsBox() async throws {
        let box = MapBox(title: "Incremental mean", parts: [MapPart(.words(TypedText(plain: "without storing past returns")))])
        let map = try files.createMap("Values", in: subject) { map in map.add(box, under: map.middle.id) }
        let query = try #require(SearchQuery("storing returns"))
        let documents = await files.searchDocuments(in: [subject])
        #expect(documents.map(\.file.id) == [map.id])
        let found = await documents.find(query)
        #expect(found.counts == [.own: 1])
        guard case .own(_, _, let there, _, _)? = found.places[.own]?.first?.spot else {
            Issue.record("nothing found")
            return
        }
        #expect(there == box.id)
        let model = DocumentModel(file: map, folder: files.writing(on: map, of: subject))
        #expect(model.find("storing returns").first?.box == box.id)
    }

    @Test func nothingFoundOffersWordsThatAreThere() async throws {
        let box = MapBox(title: "Kalman filter")
        _ = try files.createMap("Estimation", in: subject) { map in map.add(box, under: map.middle.id) }
        let query = try #require(SearchQuery("kallman")), found = await files.searchDocuments(in: [subject]).find(query)
        #expect(found.count == 0)
        #expect(found.suggestion == "kalman")
    }

    @Test func theBestPlaceComesFirst() async throws {
        let one = MapBox(title: "Policy", parts: [MapPart(.words(TypedText(plain: "it follows a gradient")))]), two = MapBox(title: "Policy gradient")
        _ = try files.createMap("Both", in: subject) { map in
            map.add(one, under: map.middle.id)
            map.add(two, under: map.middle.id)
        }
        let query = try #require(SearchQuery("policy gradient")), found = await files.searchDocuments(in: [subject]).find(query)
        #expect(found.counts[.own] == 2)
        guard case .own(_, _, let first, _, _)? = found.places[.own]?.first?.spot else {
            Issue.record("nothing found")
            return
        }
        #expect(first == two.id)
    }

    /// The bar with "1 of 2" also comes for own words, not only for slides.
    @Test func ownWordsCanBeSteppedThrough() async throws {
        let one = MapBox(title: "Policy gradient"), two = MapBox(title: "Gradient of a policy")
        let map = try files.createMap("Both", in: subject) { map in
            map.add(one, under: map.middle.id)
            map.add(two, under: map.middle.id)
        }
        let query = try #require(SearchQuery("policy gradient")), found = await files.searchDocuments(in: [subject]).find(query)
        let place = try #require(found.places[.own]?.last)
        let model = DocumentModel(file: map, folder: files.writing(on: map, of: subject))
        model.show(place, words: query.text)
        await model.markOwn(place, words: query.text)
        #expect(model.found?.hits.count == 2)
        guard case .own(_, _, let box, _, _) = place.spot else { return }
        #expect(model.found?.hit?.box == box)
        #expect(model.map?.found == [one.id, two.id])
    }

    @Test func handwritingOfAnUnknownPageLeadsNowhere() {
        let index = WritingIndex()
        #expect(index.own(["mean"], at: .zero, in: InkKey.sheet(UUID()).fileName) == nil)
        #expect(index.own(["mean"], at: .zero, in: InkKey.derivation(UUID()).fileName) == nil)
        #expect(index.own(["mean"], at: .zero, in: InkKey.page(4).fileName)?.page == 4)
    }
}
