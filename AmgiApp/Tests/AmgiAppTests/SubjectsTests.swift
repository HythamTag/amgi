import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import SwiftUI
import Testing
import UIKit
import AnkiClients
import AnkiKit
import Dependencies
@testable import Handwriting
@testable import SubjectsFeature

@MainActor
private func line(from start: CGPoint, to end: CGPoint) -> PKStroke {
    let points = (0...12).map { step in
        let part = CGFloat(step) / 12
        return PKStrokePoint(
            location: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part),
            timeOffset: Double(step) * 0.01, size: CGSize(width: 6, height: 6),
            opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
        )
    }
    return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0)))
}

@MainActor
private func ink(atHeight y: CGFloat = 300) -> PKDrawing {
    PKDrawing(strokes: [line(from: CGPoint(x: 100, y: y), to: CGPoint(x: 600, y: y))])
}

/// A folder that is gone after the test.
private final class Workplace {
    let url = URL.temporaryDirectory.appending(path: "SubjectsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    let files: SubjectFiles

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        files = SubjectFiles(root: url.appending(path: "Subjects", directoryHint: .isDirectory))
        _ = try files.subjects()
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// Slides of 960 × 540 points with a line of text each.
    func makePDF(_ name: String, pages: Int, in folder: String = "Source") throws -> URL {
        let parent = url.appending(path: folder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let target = parent.appending(path: "\(name).pdf")
        let slide = CGRect(x: 0, y: 0, width: 960, height: 540)
        try UIGraphicsPDFRenderer(bounds: slide).writePDF(to: target) { context in
            for page in 1...pages {
                context.beginPage()
                "Gradient theorem on slide \(page)".draw(
                    at: CGPoint(x: 96, y: 270), withAttributes: [.font: UIFont.systemFont(ofSize: 30)]
                )
            }
        }
        return target
    }
}

@MainActor
@Suite("Subjects", .serialized)
struct SubjectsTests {
    private let place: Workplace

    init() throws { place = try Workplace() }

    private func tools() throws -> WritingTools {
        WritingTools(defaults: try #require(UserDefaults(suiteName: "SubjectsTests.\(UUID().uuidString)")), supportsPencil: true)
    }

    private func open(pages: Int = 5) throws -> (model: DocumentModel, subject: Subject, original: Data) {
        let source = try place.makePDF("Lecture", pages: pages)
        let subject = try place.files.create("RL")
        try place.files.add(source, to: subject)
        let file = try #require(place.files.contents(of: subject).documents.first)
        let model = DocumentModel(file: file, folder: place.files.writing(on: file, of: subject), tools: try tools())
        return (model, subject, try Data(contentsOf: source))
    }

    // MARK: Files

    @Test func subjectsAreFoldersWithSafeNames() throws {
        let files = place.files
        let subject = try files.create(" Reinforcement/Learning ")
        #expect(subject.name == "Reinforcement-Learning")
        #expect(throws: SubjectFileError.self) { try files.create("Reinforcement-Learning") }
        #expect(throws: SubjectFileError.self) { try files.create(" .. ") }
        let renamed = try files.rename(subject, to: "RL")
        #expect(try files.subjects().map(\.name) == ["RL"])
        _ = try files.trash(renamed)
        #expect(try files.subjects().isEmpty)
    }

    @Test func addingKeepsFoldersAndNeverReplacesAFile() throws {
        let files = place.files
        let subject = try files.create("RL")
        let first = try place.makePDF("Lecture 10", pages: 1, in: "RL/Lectures")
        _ = try place.makePDF("Lecture 9", pages: 1, in: "RL/Lectures")
        _ = try place.makePDF("Exam", pages: 1, in: "RL/Exams")
        try Data("x".utf8).write(to: place.url.appending(path: "RL/Lectures/video.srt"))

        try files.add(place.url.appending(path: "RL", directoryHint: .isDirectory), to: subject)
        var contents = files.contents(of: subject)
        #expect(contents.folders == ["Lectures", "Exams"])
        #expect(contents.documents.map(\.name) == ["Exam", "Lecture 9", "Lecture 10"])

        // The same file once more changes nothing, another one of that name is kept
        // beside it.
        let other = try place.makePDF("Lecture 10", pages: 2, in: "Other")
        for source in [first, first, other] { try files.add(source, to: subject) }
        contents = files.contents(of: subject)
        #expect(contents.documents.filter { $0.folder == "Lectures" }.map(\.name) == ["Lecture 9", "Lecture 10", "Lecture 10 2"])
        #expect(contents.documents.allSatisfy { !$0.folder.isEmpty })
        #expect(throws: SubjectFileError.self) {
            try files.add(place.url.appending(path: "RL/Lectures/video.srt"), to: subject)
        }
    }

    @Test func aBadFileDoesNotKeepTheOthersOut() throws {
        let files = place.files
        let subject = try files.create("RL")
        let folder = place.url.appending(path: "RL", directoryHint: .isDirectory)
        _ = try place.makePDF("Lecture 1", pages: 1, in: "RL")
        try Data("not a PDF".utf8).write(to: folder.appending(path: "Lecture 2.pdf"))
        _ = try place.makePDF("Lecture 3", pages: 1, in: "RL")
        #expect(throws: SubjectFileError.self) { try files.add(folder, to: subject) }
        #expect(files.contents(of: subject).documents.map(\.name) == ["Lecture 1", "Lecture 3"])

        // Choosing the folder again adds only what is new.
        try FileManager.default.removeItem(at: folder.appending(path: "Lecture 2.pdf"))
        _ = try place.makePDF("Lecture 4", pages: 1, in: "RL")
        try files.add(folder, to: subject)
        #expect(files.contents(of: subject).documents.map(\.name) == ["Lecture 1", "Lecture 3", "Lecture 4"])
    }

    @Test func aDeckBelongsToASubject() throws {
        let subject = try place.files.create("RL")
        #expect(place.files.settings(of: subject) == SubjectSettings())
        let settings = SubjectSettings(deckID: 42, deckName: "Reinforcement Learning")
        try place.files.save(settings, of: subject)
        #expect(place.files.settings(of: subject) == settings)
        #expect(place.files.contents(of: subject) == SubjectContents())
    }

    // MARK: Layout

    @Test func everyPageIsEquallyWideAndExtraPaperMovesTheRest() {
        let slides = [CGSize(width: 960, height: 540), CGSize(width: 595, height: 842)].map(PaperLayout.slide(for:))
        #expect(slides.allSatisfy { $0.width == 1000 })
        let plain = PaperLayout(slides: slides)
        let roomy = PaperLayout(slides: slides, space: [0: 400])
        #expect(roomy.pages[0].height == plain.pages[0].height + 400)
        #expect(roomy.pages[1].minY == plain.pages[1].minY + 400)
        #expect(plain.pages(from: 0, to: 100) == [0])
        #expect(plain.pages(from: 0, to: 5000) == [0, 1])
        #expect(plain.pages(from: 9000, to: 9999).isEmpty)
        #expect(plain.page(at: 9999) == 1)

        // Mostly on the second page, and only as far as its paper goes.
        let second = plain.pages[1]
        let part = plain.part(in: CGRect(x: -50, y: second.minY - 40, width: 400, height: 300))
        #expect(part?.page == 1)
        #expect(part?.rect.minX == 0)
        #expect(part?.rect.minY == 0)
        #expect(roomy.part(in: CGRect(x: 100, y: roomy.pages[0].maxY - 100, width: 50, height: 50))?.page == 0)
    }

    @Test func paperBesideTheSlidesLeavesEverythingWhereItIs() throws {
        let slides = [CGSize(width: 960, height: 540), CGSize(width: 960, height: 540)].map(PaperLayout.slide(for:))
        let plain = PaperLayout(slides: slides), wide = PaperLayout(slides: slides, side: SidePaper(left: 250, right: 500))
        #expect(wide.pages[1].minY == plain.pages[1].minY)
        #expect(wide.pages[1].width == 1000)
        #expect(wide.pages[1].minX == plain.pages[1].minX + 250)
        #expect(wide.size.width == plain.size.width + 750)
        #expect(wide.paper(of: 1) == CGRect(x: -250, y: 0, width: 1750, height: slides[1].height))
        #expect((wide.size.width * wide.zoomOfWidth - PaperLayout.screenWidth).magnitude < 0.001)
        // A loop on the left of the slide has places below zero.
        let part = try #require(wide.part(in: CGRect(x: 60, y: wide.pages[0].minY + 50, width: 100, height: 40)))
        #expect(part.rect == CGRect(x: 60 - 16 - 250, y: 50, width: 100, height: 40))
    }

    @Test func anEdgeStaysUnderTheFinger() {
        let start = SidePaper(left: 500, right: 250)
        for side in SidePaper.Side.allCases {
            #expect(start.pulled(side, to: start.place(of: side)) == start)
            let new = start.pulled(side, to: side == .left ? 0.4 : 0.6)
            #expect((new.place(of: side) - (side == .left ? 0.4 : 0.6)).magnitude < 0.05)
            #expect(new[side] > start[side])
            #expect(new[side].truncatingRemainder(dividingBy: SidePaper.step) == 0)
        }
        // Pulled to the edge of the screen it is gone, and a narrow strip is
        // of no use to anybody.
        #expect(start.pulled(.right, to: 1).right == 0)
        #expect(start.pulled(.left, to: 0).left == 0)
        #expect(SidePaper.near(120) == SidePaper.smallest)
        #expect(SidePaper.near(488) == 500 && SidePaper.near(599) == 625 && SidePaper.near(40) == 0)
        #expect(SidePaper.near(9000) == SidePaper.largest)
    }

    // MARK: Writing

    @Test func writingIsKeptBesideThePDFWhichNeverChanges() async throws {
        let (model, subject, original) = try open()
        model.record(ink(), for: .page(2))
        model.addDerivation(page: 2, rect: CGRect(x: 100, y: 200, width: 300, height: 80))
        let derivation = try #require(model.openDerivation)
        model.rename(derivation, to: " Log trick ")
        model.record(ink(atHeight: 900), for: .derivation(derivation.id))
        #expect(model.writtenDerivations == [derivation.id])
        model.pageBecameCurrent(2)
        model.closeDerivation()
        #expect(model.saveError == nil)

        let again = DocumentModel(file: model.file, folder: model.folder, tools: try tools())
        #expect(again.drawing(for: .page(2)).strokes.count == 1)
        #expect(again.drawing(for: .page(1)).strokes.isEmpty)
        #expect(again.drawing(for: .derivation(derivation.id)).strokes.count == 1)
        #expect(again.index.derivations.map(\.title) == ["Log trick"])
        #expect(again.currentPage == 2)
        _ = try await again.export()
        #expect(try Data(contentsOf: model.file.url) == original)

        try place.files.delete(model.file, of: subject)
        #expect(!FileManager.default.fileExists(atPath: model.folder.url.path))
    }

    /// The frame belongs to the formula whose paper is open, and to nothing
    /// that is gone.
    @Test func theFrameGoesWithItsPaper() throws {
        let (model, _, _) = try open()
        let formula = CGRect(x: 100, y: 200, width: 300, height: 80)
        model.addDerivation(page: 2, rect: formula)
        #expect(model.framed == DocumentModel.Spot(page: 2, rect: formula))
        // Looking at another page changes nothing about it.
        model.show(page: 4)
        #expect(model.framed?.page == 2)
        model.record(ink(), for: .derivation(try #require(model.openDerivation).id))
        model.closeDerivation()
        #expect(model.framed == nil)
        let kept = try #require(model.index.derivations.first)
        model.open(kept)
        #expect(model.framed?.rect == formula)
        model.delete(kept)
        #expect(model.framed == nil)
        #expect(model.index.derivations.isEmpty)
    }

    @Test func aPaperWithoutAWordLeavesNothingBehind() throws {
        let (model, _, _) = try open()
        let formula = CGRect(x: 100, y: 200, width: 300, height: 80)
        model.addDerivation(page: 1, rect: formula)
        model.closeDerivation()
        #expect(model.index.derivations.isEmpty)
        // A name is reason enough to keep it.
        model.addDerivation(page: 1, rect: formula)
        model.rename(try #require(model.openDerivation), to: "Later")
        model.closeDerivation()
        #expect(model.index.derivations.map(\.title) == ["Later"])
        // So is writing of an earlier day.
        model.addDerivation(page: 1, rect: formula)
        let written = try #require(model.openDerivation).id
        model.record(ink(), for: .derivation(written))
        model.closeDerivation()
        let again = DocumentModel(file: model.file, folder: model.folder, tools: try tools())
        again.open(try #require(again.index.derivations.first { $0.id == written }))
        again.closeDerivation()
        #expect(again.index.derivations.contains { $0.id == written })
    }

    @Test func whatWasGoneToHasAFrameForAMoment() async throws {
        let (model, _, _) = try open()
        model.show(page: 3, rect: CGRect(x: 10, y: 20, width: 30, height: 40))
        #expect(model.framed?.page == 3)
        try await Task.sleep(for: .seconds(4))
        #expect(model.framed == nil)
    }

    @Test func writingIsSavedWithoutBeingAsked() async throws {
        let (model, _, _) = try open()
        model.record(ink(), for: .page(0))
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while model.folder.ink(.page(0)) == nil {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(100))
        }
        // Erased ink leaves no file behind.
        model.record(PKDrawing(), for: .page(0))
        model.save()
        #expect(model.folder.ink(.page(0)) == nil)
    }

    @Test func damagedWritingIsSetAsideAndNotReplaced() throws {
        let (model, _, _) = try open()
        let damaged = Data("not ink".utf8)
        try model.folder.save(damaged, for: .page(0))
        #expect(model.drawing(for: .page(0)).strokes.isEmpty)
        model.record(ink(), for: .page(0))
        model.save()
        let kept = try FileManager.default.contentsOfDirectory(at: model.folder.url, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.contains("damaged") }
        #expect(try kept.map { try Data(contentsOf: $0) } == [damaged])
    }

    @Test func extraPaperGrowsWithTheWritingAndOnlyEmptyPaperGoes() throws {
        let (model, _, _) = try open()
        let slide = model.layout.slides[0].height
        model.contentChanged(on: 0)
        #expect(model.layout.pages[0].height == slide)
        model.addSpace(below: 0)
        #expect(model.isStretched(0) && !model.isStretched(1))
        model.record(ink(atHeight: slide + 350), for: .page(0))
        model.contentChanged(on: 0)
        #expect(model.layout.pages[0].height == slide + 800)
        // What is written stays, and the rest goes.
        model.setStretched(0, false)
        let end = model.layout.pages[0].height
        #expect(end > slide + 400 && end < slide + 430)
        model.record(PKDrawing(), for: .page(0))
        model.setStretched(0, false)
        #expect(model.layout.pages[0].height == slide)
        #expect(model.index.space.isEmpty)
    }

    @Test func theLowerEndIsPulledToAnyHeight() throws {
        let (model, _, _) = try open()
        let slide = model.layout.slides[1].height
        model.setHeight(of: 1, to: slide + 333)
        #expect(model.layout.pages[1].height == (slide + 333).rounded())
        #expect(model.layout.pages[0].height == slide)
        // Almost nothing is nothing.
        model.setHeight(of: 1, to: slide + 20)
        #expect(model.layout.pages[1].height == slide)
        #expect(!model.isStretched(1))
        model.setHeight(of: 1, to: 99_999)
        #expect(model.layout.pages[1].height == slide + 8000)
    }

    @Test func paperBesideIsNeverNarrowerThanTheWriting() async throws {
        let (model, subject, _) = try open()
        await model.setSide(SidePaper(left: 500, right: 1000))
        #expect(model.layout.side == SidePaper(left: 500, right: 1000))
        // One line on each side, and nobody opens these pages again.
        model.record(PKDrawing(strokes: [line(from: CGPoint(x: -300, y: 100), to: CGPoint(x: -100, y: 100))]), for: .page(2))
        model.record(PKDrawing(strokes: [line(from: CGPoint(x: 1100, y: 100), to: CGPoint(x: 1400, y: 100))]), for: .page(4))
        model.save()
        let later = DocumentModel(file: model.file, folder: place.files.writing(on: model.file, of: subject), tools: try tools())
        #expect(later.side == model.side)
        #expect(later.drawing(for: .page(2)).bounds.minX < -290)
        let need = await later.sideNeed()
        #expect(need.pages == [.left: 2, .right: 4])
        // The next step that has room for it, and the page says why.
        let keeper = await later.setSide(SidePaper(left: 500, right: 0))
        #expect(keeper == 4 && later.side == SidePaper(left: 500, right: 500))
        await later.setSide(SidePaper())
        #expect(later.side == SidePaper(left: 375, right: 500))
        later.record(PKDrawing(), for: .page(2))
        later.record(PKDrawing(), for: .page(4))
        await later.setSide(SidePaper())
        #expect(later.index.side == nil)
    }

    @Test func writingFromBeforeHasNoPaperBeside() throws {
        let old = try JSONDecoder().decode(WritingIndex.self, from: Data(#"{"lastPage":3}"#.utf8))
        #expect(old.side == nil && old.lastPage == 3)
        var new = old
        new.side = SidePaper(left: 0, right: 250)
        #expect(try JSONDecoder().decode(WritingIndex.self, from: JSONEncoder().encode(new)).side == new.side)
        #expect(old.written != new.written)
    }

    /// The pencil writes left of a slide, where its places are below zero.
    @Test func inkBesideASlideKeepsItsPlace() async throws {
        let (model, _, _) = try open()
        await model.setSide(SidePaper(left: 500, right: 0))
        let page = PageView(number: 0, model: model)
        let layout = model.layout
        page.place(at: layout.pages[0].origin, paper: layout.paper(of: 0), slide: layout.slides[0], scale: 0.5)
        page.showInk(visible: page.bounds)
        #expect(page.frame.width == 750 && page.bounds.minX == -250)
        #expect(page.canvas.contentSize.width == 750)
        // Where the slide begins, the canvas has 500 points of paper before it.
        page.canvas.drawing = PKDrawing(strokes: [line(from: CGPoint(x: 100, y: 80), to: CGPoint(x: 400, y: 80))])
        page.canvasViewDrawingDidChange(page.canvas)
        let kept = model.drawing(for: .page(0))
        #expect((kept.bounds.minX + 400).magnitude < 8 && (kept.bounds.maxX + 100).magnitude < 8)
        // Narrower paper moves the ink on the canvas and not on the page.
        page.place(at: .zero, paper: CGRect(x: -450, y: 0, width: 1450, height: layout.slides[0].height), slide: layout.slides[0], scale: 0.5)
        #expect((page.canvas.drawing.bounds.minX - 50).magnitude < 8)
        #expect((page.canvas.ink.bounds.minX - kept.bounds.minX).magnitude < 0.5)
        #expect(Set(page.canvas.ink.strokes.map(\.mark)) == Set(kept.strokes.map(\.mark)))
    }

    /// Writing and printed words in one loop: that closed the app once.
    @Test func aLoopTakesWritingAndPrintTogether() throws {
        let (model, _, _) = try open()
        let page = PageView(number: 0, model: model), layout = model.layout
        page.place(at: layout.pages[0].origin, paper: layout.paper(of: 0), slide: layout.slides[0], scale: 1)
        model.record(PKDrawing(strokes: [line(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 400, y: 200))]), for: .page(0))
        let hands = try #require(page.hands), loop = CGRect(x: 100, y: 100, width: 500, height: 200)
        hands.pick(in: CGPath(rect: loop, transform: nil))
        let picked = try #require(model.picked), area = try #require(picked.area)
        #expect(picked.ink.count == 1)
        #expect(area.contains(loop) && area.contains(picked.rect))
    }

    /// Whoever changes the index may read it meanwhile.
    @Test func aChangeMayReadWhatItChanges() throws {
        let (model, _, _) = try open()
        model.changeIndex { $0.lastPage = model.index.lastPage + 2 }
        model.changePages { $0.lastPage += model.index.lastPage }
        #expect(model.index.lastPage == 4)
    }

    @Test func derivationsAreNumberedInReadingOrder() throws {
        let (model, _, _) = try open()
        for (page, y) in [(3, 100.0), (1, 400.0), (1, 50.0)] {
            model.addDerivation(page: page, rect: CGRect(x: 10, y: y, width: 100, height: 40))
        }
        let sorted = model.index.sortedDerivations
        #expect(sorted.map(\.page) == [1, 1, 3])
        #expect(sorted.map { model.index.number(of: $0) } == [1, 2, 1])
        model.delete(sorted[0])
        #expect(model.index.sortedDerivations.map { model.index.number(of: $0) } == [1, 1])
    }

    @Test func searchFindsTextAndItsPlaceOnPaper() throws {
        let (model, _, _) = try open()
        let hits = model.find("slide 4")
        #expect(hits.map(\.page) == [3])
        let rect = try #require(hits.first?.rect)
        #expect(rect.minX > 100 && rect.maxX < 700)
        #expect(rect.midY > 270 && rect.midY < 330)
        #expect(model.find("nowhere").isEmpty)
    }

    // MARK: Export

    @Test func theNewPDFHoldsSlidesInkAndDerivations() async throws {
        let (model, _, _) = try open(pages: 3)
        model.record(ink(atHeight: 100), for: .page(1))
        model.addDerivation(page: 1, rect: CGRect(x: 90, y: 270, width: 500, height: 60))
        let derivation = try #require(model.openDerivation)
        // Long enough for a second sheet.
        model.record(PKDrawing(strokes: ink(atHeight: 60).strokes + ink(atHeight: 1700).strokes), for: .derivation(derivation.id))

        let pdf = try #require(PDFDocument(url: try await model.export()))
        #expect(pdf.pageCount == 5)
        #expect(pdf.page(at: 1)?.string?.contains("slide 2") == true)
        #expect(pdf.page(at: 4)?.string?.contains("slide 3") == true)

        let size = model.layout.slides[1], strip = CGRect(x: 200, y: 90, width: 200, height: 20)
        func picture(_ url: URL) async throws -> Data {
            let look = PageLook(base: .pdf(url, page: 1), size: size)
            return try #require(await PageRenderer().image(of: look, region: strip, pixels: 200)?.pngData())
        }
        #expect(try await picture(model.file.url) != picture(try #require(pdf.documentURL)))
    }

    @Test func aFormulaAsLargeAsAPageLeavesRoomForItsSteps() async throws {
        let (model, _, _) = try open(pages: 1)
        model.addDerivation(page: 0, rect: CGRect(x: 0, y: 0, width: 300, height: 562))
        let derivation = try #require(model.openDerivation)
        model.record(ink(atHeight: 300), for: .derivation(derivation.id))
        let pdf = try #require(PDFDocument(url: try await model.export()))
        #expect(pdf.pageCount == 2)
    }

    // MARK: Loops

    @Test func aLoopOfTheAIPenAsksAndNothingElse() throws {
        let (model, _, _) = try open(pages: 2)
        let piece = Piece(page: 1, rect: CGRect(x: 100, y: 100, width: 200, height: 60)), loop = CGRect(x: 300, y: 400, width: 200, height: 60)
        model.isLooping = true
        model.looped(piece, at: loop)
        #expect(model.asked?.piece.rect == piece.rect && model.asked?.loop == loop)
        #expect(!model.isLooping && model.piece == nil, "the pen from before is back, and there is no other menu")
        #expect(model.framed == DocumentModel.Spot(page: 1, rect: piece.rect), "the piece stays marked")
        // Whoever goes on writing without a question is done with it.
        model.leaveAsked()
        #expect(model.asked == nil && model.framed == nil)
        model.ask(about: piece, at: loop)
        model.asked?.words = "Why"
        model.leaveAsked()
        #expect(model.asked != nil, "words that were begun stay")
        model.asked = nil
    }

    @Test func aLoopCanCoverInstead() throws {
        let (model, _, _) = try open(pages: 1)
        model.loopToCover()
        #expect(model.isLooping && model.loopGoal == .cover)
        model.looped(Piece(page: 0, rect: CGRect(x: 100, y: 100, width: 200, height: 60)), at: .zero)
        #expect(model.index.covers.count == 1 && model.asked == nil && !model.isLooping && model.loopGoal == .ask)
        // The next one asks again.
        model.isLooping = true
        #expect(model.isAsking)
        model.stopLooping()
    }

    @Test func twoLoopsMakeACard() async throws {
        let (model, _, _) = try open(pages: 2)
        let actions = DocumentActions(model, message: DocumentMessage()) { _ in }
        model.loopQuestion()
        #expect(model.isLooping && model.loopGoal == .question && !model.isAsking && model.saysLoop)
        model.looped(Piece(page: 0, rect: CGRect(x: 100, y: 100, width: 200, height: 60)), at: .zero)
        #expect(!model.isLooping && model.asked == nil)
        actions.grant(try #require(model.wish))
        model.wish = nil
        // No sheet yet: it goes straight on to the answer.
        let maker = try #require(model.cardInWaiting)
        #expect(actions.cardMaker == nil && model.isLooping && model.loopGoal == .answer && maker.hasPicture && !maker.hasAnswer)
        model.looped(Piece(page: 1, rect: CGRect(x: 100, y: 300, width: 200, height: 60)), at: .zero)
        for _ in 0..<200 where model.wish == nil { try await Task.sleep(for: .milliseconds(50)) }
        actions.grant(try #require(model.wish))
        #expect(actions.cardMaker === maker && maker.hasAnswer)
    }

    @Test func aLoopCanBeTheAnswerOfACard() async throws {
        let (model, _, _) = try open(pages: 2)
        let piece = Piece(page: 1, rect: CGRect(x: 100, y: 100, width: 200, height: 60))
        func begun() -> CardMakerModel {
            let maker = CardMakerModel(deckID: nil) { nil }
            maker.onCircle = { [weak model] in model?.loopAnswer(for: $0) }
            return maker
        }
        func cameBack(_ maker: CardMakerModel) async throws {
            for _ in 0..<200 where model.wish == nil { try await Task.sleep(for: .milliseconds(50)) }
            #expect(model.wish == .goOn(maker))
            model.wish = nil
        }

        let maker = begun()
        #expect(maker.canCircle && !maker.hasAnswer)
        maker.onCircle?(maker)
        #expect(model.isLooping && model.loopGoal == .answer && model.saysLoop)
        #expect(!model.isAsking, "the AI Pen is not the one that is held")
        model.looped(piece, at: .zero)
        #expect(!model.isLooping && model.asked == nil && model.index.covers.isEmpty)
        try await cameBack(maker)
        #expect(maker.answerPicture != nil && maker.answerKind == .typed && maker.hasAnswer && !maker.canCircle)

        // Whoever finds no answer gets the card back as it was.
        let other = begun()
        other.questionText = "Why?"
        other.onCircle?(other)
        model.stopLooping()
        try await cameBack(other)
        #expect(!other.hasAnswer && other.questionText == "Why?" && model.cardInWaiting == nil)

        // The AI Pen is no way out either.
        other.onCircle?(other)
        model.isAsking = true
        #expect(!model.isLooping)
        try await cameBack(other)
    }

    @Test func whatIsPrintedInAreaIsAPieceOfTheSlide() throws {
        let (model, _, _) = try open(pages: 1)
        let slide = try #require(model.layout.slides.first)
        #expect(model.printed(in: CGRect(x: 100, y: 100, width: 200, height: 60), on: 0)?.rect == CGRect(x: 100, y: 100, width: 200, height: 60))
        #expect(model.printed(in: CGRect(x: 100, y: slide.height + 20, width: 200, height: 60), on: 0) == nil, "the paper below a slide has nothing printed on it")
        #expect(model.printed(in: CGRect(x: 100, y: 100, width: 2, height: 2), on: 0) == nil)
    }

    /// Two lines of a slide don't grow together, and the signs of a list go.
    @Test func theLinesOfASlideBecomeOneText() {
        func row(_ text: String, _ y: CGFloat, _ height: CGFloat = 12) -> (text: String, rect: CGRect) { (text, CGRect(x: 10, y: y, width: 200, height: height)) }
        #expect(PrintedText.joined("▶ A policy gives every▶ We want it", lines: [row("▶ A policy gives every", 100), row("▶ We want it", 80)]) == "A policy gives every We want it")
        #expect(PrintedText.joined("the expectedreturn", lines: [row("the expected", 100), row("return", 80)]) == "the expected return")
        // A lowered sign stays at its letter.
        #expect(PrintedText.joined("πθ(a | s)", lines: [row("π", 100), row("θ", 97, 7), row("(a | s)", 100)]) == "πθ(a | s)")
        #expect(PrintedText.joined("one\n  two", lines: []) == "one two")
        // Other signs than in the whole text change nothing.
        #expect(PrintedText.joined("ab cd", lines: [row("ab", 100), row("cde", 80)]) == "ab cd")
        #expect(PrintedText.joined("a • b", lines: [row("a • b", 100)]) == "a • b")
    }

    @Test func aLoopThroughAWordTakesAllOfIt() throws {
        // "one two" and a row below it.
        let rows = [("one two", 100.0), ("three", 130.0)]
        let signs = rows.flatMap { text, y in
            text.enumerated().map { $1 == " " ? nil : CGRect(x: 100 + Double($0) * 10, y: y, width: 10, height: 20) } + [nil]
        }
        let words = WholeWords(signs: signs)
        // Through the "o" of "two", and only just into the row below.
        let loop = CGRect(x: 95, y: 95, width: 65, height: 40)
        #expect(words.area(for: loop, trims: true) == CGRect(x: 95, y: 95, width: 75, height: 35))
        #expect(words.area(for: loop, trims: false) == CGRect(x: 95, y: 95, width: 75, height: 40), "writing could be there")
        // Hardly any of "two", and nothing at all.
        #expect(words.area(for: CGRect(x: 95, y: 95, width: 48, height: 26), trims: true).maxX == 143)
        let empty = CGRect(x: 400, y: 100, width: 50, height: 50)
        #expect(words.area(for: empty, trims: true) == empty)
        // A long formula without a space stays as it was looped.
        let long = WholeWords(signs: (0..<40).map { CGRect(x: 100 + Double($0) * 10, y: 100, width: 10, height: 20) })
        #expect(long.area(for: CGRect(x: 90, y: 90, width: 227, height: 40), trims: true).maxX == 320)
    }

    @Test func theSignsOfASlideAreFound() throws {
        let (model, _, _) = try open(pages: 1)
        let paper = try #require(model.document?.printedPage(at: 0)), signs = WholeWords(paper).signs.compactMap(\.self)
        #expect(signs.count > 5)
        let text = signs.reduce(CGRect.null) { $0.union($1) }
        let loop = CGRect(x: text.minX - 5, y: text.minY - 5, width: text.width * 0.7, height: text.height + 10)
        let piece = try #require(model.printed(in: loop, on: 0))
        #expect(piece.rect.contains(loop.insetBy(dx: 1, dy: 1)))
        #expect(signs.allSatisfy { piece.rect.insetBy(dx: -0.01, dy: -0.01).contains($0) || !loop.contains(CGPoint(x: $0.midX, y: $0.midY)) })
    }

    // MARK: Screen

    @Test func pagesLoadAsNeededAndACircleMakesADerivation() async throws {
        let (model, _, _) = try open(pages: 40)
        func content(looping: Bool = false) -> DocumentPages.Content {
            DocumentPages.Content(
                layout: model.layout, index: model.index, openDerivation: model.openDerivation?.id, isLooping: looping,
                mode: model.mode, liftedCovers: model.liftedCovers, target: model.target, allowsFinger: false, accent: Color(uiColor: .systemBlue)
            )
        }
        let view = DocumentPagesView(model: model, content: content())
        var loopFrame = CGRect.null
        view.onPiece = { piece, frame in
            loopFrame = frame
            model.take(piece)
        }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1032, height: 800)
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        view.frame = window.bounds
        controller.view.addSubview(view)
        view.layoutIfNeeded()

        #expect(view.pages.count < 8)
        let first = try #require(view.pages[0])
        #expect(first.frame.width == 1000)
        #expect(first.canvas.frame.size == first.bounds.size)
        #expect(!view.scrollView.panGestureRecognizer.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.pencil.rawValue)))

        // The page that was written on last stays, so that "Undo" still works
        // after scrolling.
        first.canvas.drawing = ink()
        first.canvasViewDrawingDidChange(first.canvas)
        #expect(model.drawing(for: .page(0)).strokes.count == 1)
        model.show(page: 30)
        view.show(content())
        #expect(view.pages[30] != nil)
        #expect(view.pages[0] != nil)
        #expect(view.pages[5] == nil)
        #expect((view.scrollView.contentOffset.y - (model.layout.pages[30].minY - PaperLayout.gap)).magnitude < 1)

        // Ink and slide keep their place after a pinch.
        view.scrollView.contentOffset.y *= 2
        view.scrollViewDidEndZooming(view.scrollView, with: nil, atScale: 2)
        let page = try #require(view.pages[30])
        #expect(view.scrollView.zoomScale == 1)
        #expect(page.frame.width == 2000)
        #expect(page.canvas.zoomScale == 2)
        #expect(page.canvas.contentSize == page.bounds.size)
        // The canvas is not as large as the zoomed page, but covers what is seen of it.
        #expect(page.canvas.frame.width < 1600)
        let seen = page.convert(view.bounds, from: view).intersection(page.bounds)
        #expect(page.canvas.frame.insetBy(dx: -1, dy: -1).contains(seen))
        #expect(page.canvas.contentOffset == page.canvas.frame.origin)

        let picker = try #require(view.subviews.compactMap { $0 as? FormulaPickerView }.first)
        #expect(picker.isHidden)
        view.show(content(looping: true))
        #expect(!picker.isHidden)
        picker.onPick?(CGRect(x: 232, y: 332, width: 400, height: 100))
        // The menu points at the loop as it was drawn.
        #expect((loopFrame.minX - 232).magnitude < 1 && (loopFrame.width - 400).magnitude < 1)
        let piece = try #require(model.piece)
        #expect(!model.isLooping)
        #expect(model.openDerivation == nil)
        model.writeBeside(piece)
        #expect(model.piece == nil)
        let derivation = try #require(model.openDerivation)
        #expect(derivation.page == 30)
        #expect((derivation.rect.width - 200).magnitude < 1)
        view.show(content())
        #expect(view.pages[30]?.subviews.contains { $0 is MarkButton } == true)

        // Covers hide only in a test, and a tap lifts them.
        model.cover(Piece(page: 30, rect: CGRect(x: 100, y: 100, width: 200, height: 60)))
        view.show(content())
        let shown = try #require(view.pages[30])
        let cover = try #require(shown.subviews.compactMap { $0 as? CoverButton }.first)
        #expect(cover.backgroundColor == .clear)
        #expect(!cover.isUserInteractionEnabled && shown.canvas.isUserInteractionEnabled)
        model.setMode(.test)
        view.show(content())
        #expect(cover.backgroundColor != .clear)
        #expect(cover.isUserInteractionEnabled && !shown.canvas.isUserInteractionEnabled)
        #expect(view.scrollView.panGestureRecognizer.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.pencil.rawValue)))
        cover.sendActions(for: .touchUpInside)
        view.show(content())
        #expect(cover.backgroundColor == .clear)
    }

    // MARK: Covers

    @Test func everyTestStartsWithEverythingHidden() throws {
        let (model, _, _) = try open()
        model.cover(Piece(page: 1, rect: CGRect(x: 1, y: 2, width: 30, height: 40)))
        let cover = try #require(model.index.covers.first)
        model.setMode(.test)
        model.toggle(cover)
        #expect(model.liftedCovers == [cover.id])
        model.toggle(cover)
        #expect(model.liftedCovers.isEmpty)
        model.toggle(cover)
        model.setMode(.write)
        model.setMode(.test)
        #expect(model.liftedCovers.isEmpty)

        model.save()
        let again = DocumentModel(file: model.file, folder: model.folder, tools: try tools())
        #expect(again.index.covers == [cover])
        again.delete(cover)
        again.save()
        #expect(model.folder.loadIndex().covers.isEmpty)
    }

    /// Without this, an update of the app would lose all derivations.
    @Test func anIndexOfAnOlderVersionStaysReadable() throws {
        let folder = WritingFolder(url: place.url.appending(path: "Old", directoryHint: .isDirectory))
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let old = """
        {"derivations":[{"id":"A4D7E190-F1B7-4422-AA88-F46CAE193FAC","created":0,"title":"Log trick","page":2,\
        "rect":[[1,2],[30,40]]}],"space":{"3":400},"lastPage":7}
        """
        try Data(old.utf8).write(to: folder.url.appending(path: "index.json"))
        let index = folder.loadIndex()
        #expect(index.derivations.map(\.title) == ["Log trick"])
        #expect(index.space == [3: 400])
        #expect(index.lastPage == 7)
        #expect(index.covers.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == ["index.json"])
    }

    // MARK: Cards

    private final class Collection: @unchecked Sendable {
        private let lock = NSLock()
        private var _media: [String: Data] = [:]
        private var _notes: [(fields: [String], deck: DeckID)] = []
        var media: [String: Data] { lock.withLock { _media } }
        var notes: [(fields: [String], deck: DeckID)] { lock.withLock { _notes } }
        func save(_ data: Data, _ name: String) { lock.withLock { _media[name] = data } }
        func delete(_ name: String) { lock.withLock { _media[name] = nil } }
        func add(_ fields: [String], _ deck: DeckID) -> NoteID {
            lock.withLock {
                _notes.append((fields, deck))
                return NoteID(rawValue: Int64(_notes.count))
            }
        }
    }

    private struct NoRoom: Error {}

    private func maker(_ collection: Collection, fails: Bool = false, answer: PKDrawing) -> CardMakerModel {
        withDependencies {
            $0.deckClient.fetchAll = {
                [DeckInfo(id: DeckID(1), name: "Default"), DeckInfo(id: DeckID(7), name: "RL::Lectures")]
            }
            $0.mediaClient.save = { data, name in collection.save(data, name) }
            $0.mediaClient.delete = { collection.delete($0) }
            $0.cardWriter.add = { fields, deck in
                if fails { throw NoRoom() }
                return collection.add(fields, deck)
            }
        } operation: {
            CardMakerModel(deckID: DeckID(7), answer: answer) {
                UIGraphicsImageRenderer(size: CGSize(width: 20, height: 10)).image { $0.fill(CGRect(x: 0, y: 0, width: 20, height: 10)) }
            }
        }
    }

    @Test func aPieceBecomesACardInTheDeckOfItsSubject() async throws {
        let collection = Collection()
        let model = maker(collection, answer: ink())
        #expect(!model.canSave)
        await model.load()
        #expect(model.deck?.id == DeckID(7))
        model.questionText = "Why is this < 1?"
        #expect(await model.save())
        let note = try #require(collection.notes.first)
        #expect(note.deck == DeckID(7))
        #expect(collection.media.count == 2)
        #expect(note.fields[0].hasSuffix("<br>Why is this &lt; 1?"))
        for (name, data) in collection.media {
            #expect(note.fields.contains { $0.contains("<img src=\"\(name)\">") })
            #expect(UIImage(data: data) != nil)
        }
    }

    @Test(arguments: [true, false]) func aNewCardIsLinkedToItsPageUnlessSwitchedOff(isLinked: Bool) async {
        let model = maker(Collection(), answer: ink())
        await model.load()
        var linked: [NoteID] = []
        model.link = CardPageLink(title: "Link to Page 13") { linked.append($0) }
        #expect(model.isLinked)
        model.isLinked = isLinked
        #expect(await model.save())
        #expect(linked == (isLinked ? [NoteID(rawValue: 1)] : []))
    }

    /// Five cards in a row without opening the sheet again.
    @Test func theNextCardStartsEmptyInTheSameDeck() async {
        let collection = Collection()
        let model = maker(collection, answer: ink())
        await model.load()
        #expect(await model.save())
        model.startNext()
        #expect(model.added == 1)
        #expect(!model.hasPicture && !model.hasAnswer && !model.canSave)
        #expect(model.deck?.id == DeckID(7))
        model.questionKind = .typed
        model.answerKind = .typed
        model.questionText = "Why?"
        model.answerText = "Because"
        #expect(await model.save())
        #expect(model.added == 2)
        #expect(collection.notes.map(\.deck) == [DeckID(7), DeckID(7)])
        #expect(collection.notes.last?.fields == ["Why?", "Because"])
    }

    @Test func aCardThatFailsLeavesNoPicturesBehind() async throws {
        let collection = Collection()
        let model = maker(collection, fails: true, answer: ink())
        await model.load()
        #expect(await model.save() == false)
        #expect(collection.media.isEmpty)
        #expect(model.error != nil)
        #expect(model.canSave)
    }

    /// "Cloze" has two fields too, but makes no card without a gap.
    @Test func aCardUsesTheBasicNoteType() {
        #expect(CardText.rank(name: "Basic", fieldCount: 2) == 0)
        #expect(CardText.rank(name: "Basic (and reversed card)", fieldCount: 2) == 1)
        #expect(CardText.rank(name: "Vocabulary", fieldCount: 2) == 2)
        #expect(CardText.rank(name: "Cloze", fieldCount: 2) == nil)
        #expect(CardText.rank(name: "Exam", fieldCount: 5) == nil)
        #expect(CardText.html("a < b\n\\(x\\)") == "a &lt; b<br>\\(x\\)")
    }

    /// Then the card is shown as it will look, and not as code.
    @Test func aTypedSideKnowsItsFormulas() {
        #expect(CardText.hasFormula("The weights \\(\\theta\\) go up."))
        #expect(CardText.hasFormula("\\[\nV = R\n\\]"))
        for text in ["", "a (b) and [c]", "it opens \\( and never closes", "\\) \\("] { #expect(!CardText.hasFormula(text), "\(text)") }
        let short = CardText.height(of: "\\(x\\)"), long = CardText.height(of: Array(repeating: "\\(x\\)", count: 6).joined(separator: "\n"))
        #expect(short < long)
        #expect(CardText.height(of: String(repeating: "words ", count: 900)) == 340, "the rest is there to scroll")
    }

    @Test func aCardNeedsAnAnswer() async throws {
        let model = maker(Collection(), answer: PKDrawing())
        await model.load()
        #expect(!model.canSave)
        model.answerKind = .typed
        model.answerText = "  "
        #expect(!model.canSave)
        model.answerText = "Because"
        #expect(model.canSave)
    }
}
