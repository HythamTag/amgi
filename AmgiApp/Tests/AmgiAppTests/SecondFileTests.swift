import CoreGraphics
import Foundation
import PencilKit
import SwiftUI
import Testing
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// Two files side by side with one set of pens.
@Suite("A second file", .serialized)
@MainActor
final class SecondFileTests {
    private let root = URL.temporaryDirectory.appending(path: "SecondFileTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let store: FolderStore
    private let subject: Subject

    init() throws {
        let files = SubjectFiles(root: root)
        store = FolderStore(files: files, recent: RecentFiles(defaults: try #require(UserDefaults(suiteName: "SecondFileTests.\(UUID())"))))
        subject = try files.create("RL")
        store.load()
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func notebook(_ name: String) throws -> SubjectFile { try store.files.createNotebook(name, in: subject) }

    private func open(_ file: SubjectFile) throws -> DocumentModel { try store.open(file, of: subject) }

    private func source(of file: SubjectFile) -> PageItem.Source {
        PageItem.Source(subject: subject.id, file: file.id, name: file.name, page: 0, rect: .zero)
    }

    private var ink: PKDrawing {
        let points = (0...12).map { step in
            PKStrokePoint(
                location: CGPoint(x: 100 + CGFloat(step) * 20, y: 300), timeOffset: Double(step) * 0.01, size: CGSize(width: 6, height: 6),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
    }

    // MARK: Files

    @Test func aFileIsNeverOfferedBesideItself() throws {
        let sheet = try notebook("Sheet"), slides = try notebook("Slides")
        let model = try open(sheet)
        #expect(model.canHaveSecond)
        #expect(model.secondFiles().all.map(\.id) == [slides.id])
        try model.openSecond(slides)
        // The one that is there is still in the list, with a mark.
        #expect(model.secondFiles().all.map(\.id) == [slides.id])
    }

    @Test func theSolutionOfASheetComesFirst() throws {
        let sheet = try notebook("Sheet"), model = try open(sheet)
        var contents = model.secondFiles()
        #expect(model.fitting(in: contents).isEmpty)
        // Only PDFs are sheets with solutions.
        let folder = subject.url
        let exam = SubjectFile(url: folder.appending(path: "Exam WS24.pdf"), folder: "")
        let solution = SubjectFile(url: folder.appending(path: "Exam WS24 Solution.pdf"), folder: "")
        let other = SubjectFile(url: folder.appending(path: "Exam SS24 Solution.pdf"), folder: "")
        contents.documents = [other, solution]
        let paper = DocumentModel(file: exam, folder: store.files.writing(on: exam, of: subject))
        #expect(paper.fitting(in: contents).map(\.id) == [solution.id])
        paper.changeIndex { $0.second = other.id }
        #expect(paper.fitting(in: contents).map(\.id) == [solution.id, other.id])
        contents.documents = [exam, other]
        let answers = DocumentModel(file: solution, folder: store.files.writing(on: solution, of: subject))
        #expect(answers.fitting(in: contents).map(\.id) == [exam.id])
    }

    @Test func bothAreSavedWhenTheyClose() throws {
        let sheet = try notebook("Sheet"), slides = try notebook("Slides")
        let model = try open(sheet)
        try model.openSecond(slides)
        let second = try #require(model.second), key = InkKey.sheet(try #require(second.index.notebook?.pages.first?.id))
        second.record(ink, for: key)
        model.closeSecond()
        #expect(model.second == nil && !model.hasCompany)
        #expect(try open(slides).drawing(for: key).strokes.count == 1)
        // It is the first of the list the next time.
        model.save()
        #expect(try open(sheet).index.second == slides.id)
    }

    @Test func whatLiesBesideIsNoOlderVersion() throws {
        var index = WritingIndex()
        index.second = "Notebooks/Slides.amginotebook"
        #expect(index.written == WritingIndex())
        let old = try JSONDecoder().decode(WritingIndex.self, from: Data(#"{"lastPage":3}"#.utf8))
        #expect(old.second == nil && old.lastPage == 3)
    }

    // MARK: Links

    @Test func aLinkToTheOtherFileOnlyShowsItsPlace() throws {
        let sheet = try notebook("Sheet"), slides = try notebook("Slides")
        let model = try open(sheet)
        try model.openSecond(slides)
        let second = try #require(model.second)
        #expect(try model.document(of: source(of: slides)) === second)
        #expect(model.showsAsSecond(second))
        #expect(try second.document(of: source(of: sheet)) === model)
        #expect(!model.showsAsSecond(model))
    }

    @Test func aLinkOfTheSecondGoesOnBesideTheFirst() throws {
        let sheet = try notebook("Sheet"), slides = try notebook("Slides"), book = try notebook("Book")
        let model = try open(sheet)
        try model.openSecond(slides)
        let slidesModel = try #require(model.second)
        let new = try #require(try slidesModel.document(of: source(of: book)))
        #expect(new.tools === model.tools)
        model.show(second: new)
        #expect(model.second === new && new.origin === slidesModel && new.host === model)
        #expect(model.openDocuments.count == 3)
        // Back again, not once more from the disk.
        #expect(try new.document(of: source(of: slides)) === slidesModel)
        model.show(second: slidesModel)
        #expect(model.second === slidesModel && slidesModel.origin == nil)
    }

    @Test func itComesBackWithTheFirst() throws {
        let sheet = try notebook("Sheet"), slides = try notebook("Slides")
        let model = try open(sheet)
        try model.openSecond(slides)
        model.closeSecond(isLeaving: true)
        #expect(model.second == nil)
        let again = try #require(try model.reopened())
        again.bringSecondBack()
        #expect(again.second?.file.id == slides.id)
        // Whoever closes it doesn't want it back.
        again.closeSecond()
        again.bringSecondBack()
        #expect(again.second == nil)
    }

    // MARK: Pens

    @Test func thePensAreForBoth() throws {
        let model = try open(try notebook("Sheet"))
        try model.openSecond(try notebook("Slides"))
        let second = try #require(model.second)
        #expect(second.tools === model.tools && model.showsPens && second.mode == .write)
        #expect(model.front === model)
        second.comesToFront()
        #expect(model.front === second)
        model.comesToFront()
        #expect(model.front === model)
        // In a test the second one can only be read.
        model.setMode(.test)
        #expect(second.mode == .read && !model.showsPens)
        model.setMode(.write)
        #expect(second.mode == .write && model.showsPens)
        second.comesToFront()
        model.closeSecond()
        #expect(model.front === model && model.showsPens)
    }

    @Test func onlyOneLoopIsAsked() throws {
        let model = try open(try notebook("Sheet"))
        try model.openSecond(try notebook("Slides"))
        let second = try #require(model.second)
        model.isLooping = true
        second.isLooping = true
        second.take(Piece(page: 0, rect: CGRect(x: 10, y: 10, width: 100, height: 100)))
        #expect(!model.isLooping && !second.isLooping)
        #expect(second.piece != nil && model.piece == nil)
    }

    @Test func theAnswerOfACardCanBeInTheOtherFile() async throws {
        let model = try open(try notebook("Sheet")), maker = CardMakerModel(deckID: nil) { nil }
        // The solution is opened only while someone looks for the answer.
        model.loopAnswer(for: maker)
        try model.openSecond(try notebook("Solution"))
        let second = try #require(model.second)
        #expect(second.isLooping && second.loopGoal == .answer)
        #expect(model.saysLoop && !second.saysLoop, "one hint is enough")
        second.looped(Piece(page: 0, rect: CGRect(x: 10, y: 10, width: 300, height: 100)), at: .zero)
        #expect(!model.isLooping && !second.isLooping && model.cardInWaiting == nil)
        // It comes up where the loop was drawn: that file is surely in sight.
        for _ in 0..<200 where second.wish == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(second.wish == .goOn(maker) && maker.hasAnswer)

        // A file that is closed gives its card to the one that stays.
        second.wish = nil
        second.loopAnswer(for: maker)
        model.closeSecond()
        #expect(model.isLooping && model.cardInWaiting === maker)
        model.stopLooping()
        for _ in 0..<200 where model.wish == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.wish == .goOn(maker))
    }

    @Test func thePensMakeRoomForTheBarOfAMap() throws {
        let model = try open(try notebook("Sheet"))
        let file = try store.files.createMap("Value", in: subject)
        try model.openSecond(file)
        let second = try #require(model.second), map = try #require(second.map)
        #expect(model.showsPens)
        // The menu of a box is beside it, a test needs the lower edge.
        map.choose(map.map.middle.id)
        #expect(!second.hasMapBar && model.showsPens)
        map.setTest(MapTest(of: map.map))
        #expect(second.hasMapBar && !model.showsPens)
        map.setTest(nil)
        #expect(model.showsPens)
    }

    // MARK: Room

    @Test func neitherFileGetsTooSmall() {
        #expect(FileShare.near(0.51) == 0.5)
        #expect(FileShare.near(0.05) == 0.3)
        #expect(FileShare.near(0.95) == 0.7)
        #expect(FileShare.near(0.6) == 0.6)
        let across = CGSize(width: 1000, height: 700), upright = CGSize(width: 700, height: 1000)
        let wide = FileSide.usual(in: across).room(of: 0.6, in: across), tall = FileSide.usual(in: upright).room(of: 0.5, in: upright)
        #expect((wide.trailing - 400).magnitude < 0.01 && wide.bottom == 0)
        #expect(tall.bottom == 500 && tall.trailing == 0)
    }
}
