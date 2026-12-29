import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import SwiftUI
import Testing
import Theme
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

@MainActor
@Suite("Notebooks", .serialized)
struct NotebookTests {
    private let place: Place

    private final class Place {
        let url = URL.temporaryDirectory.appending(path: "NotebookTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let files: SubjectFiles
        let subject: Subject

        init() throws {
            files = SubjectFiles(root: url.appending(path: "Subjects", directoryHint: .isDirectory))
            _ = try files.subjects()
            subject = try files.create("RL")
        }

        deinit { try? FileManager.default.removeItem(at: url) }
    }

    init() throws { place = try Place() }

    // MARK: Helpers

    private func ink(at y: CGFloat, color: UIColor = .black) -> PKDrawing {
        let points = (0...10).map { step in
            PKStrokePoint(
                location: CGPoint(x: 200 + CGFloat(step) * 40, y: y), timeOffset: Double(step) * 0.01,
                size: CGSize(width: 8, height: 8), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: color), path: path)])
    }

    private func tools() throws -> WritingTools {
        WritingTools(defaults: try #require(UserDefaults(suiteName: "NotebookTests.\(UUID().uuidString)")), supportsPencil: true)
    }

    private func open(_ file: SubjectFile) throws -> DocumentModel {
        DocumentModel(file: file, folder: place.files.writing(on: file, of: place.subject), tools: try tools())
    }

    private func notebook(_ look: Notebook = .new(), name: String = "Proofs") throws -> DocumentModel {
        try open(try place.files.createNotebook(name, look, in: place.subject))
    }

    /// The heights where something is written, page by page.
    private func written(_ model: DocumentModel) -> [CGFloat?] {
        (0..<model.pageCount).map { page in
            let drawing = model.drawing(for: model.key(of: page))
            return drawing.strokes.isEmpty ? nil : drawing.bounds.midY.rounded()
        }
    }

    /// Red, green and blue at a place of a picture, from 0 to 255.
    private func colour(in image: UIImage, at point: CGPoint) throws -> [Int] {
        let picture = try #require(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(picture, in: CGRect(
            x: -point.x, y: point.y - CGFloat(picture.height) + 1, width: CGFloat(picture.width), height: CGFloat(picture.height)
        ))
        return pixel.prefix(3).map(Int.init)
    }

    // MARK: Files

    @Test func aNotebookIsOneThingInItsFolder() throws {
        let files = place.files
        let file = try files.createNotebook("Week 1", in: place.subject)
        #expect(try files.createNotebook("Week 1", in: place.subject).name == "Week 1 2")
        let model = try open(file)
        model.record(ink(at: 300), for: model.key(of: 0))
        model.save()
        let contents = files.contents(of: place.subject)
        #expect(contents.notebooks.map(\.name) == ["Week 1", "Week 1 2"])
        #expect(contents.documents.isEmpty)
        #expect(written(try open(file)) == [300])

        let renamed = try files.rename(file, to: "Proofs", of: place.subject)
        #expect(written(try open(renamed)) == [300])
        #expect(throws: SubjectFileError.self) { try files.rename(renamed, to: "Week 1 2", of: place.subject) }
        try files.delete(renamed, of: place.subject)
        #expect(files.contents(of: place.subject).notebooks.map(\.name) == ["Week 1 2"])
    }

    @Test func aRenamedPDFKeepsItsWriting() throws {
        let source = place.url.appending(path: "Lecture.pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: source) { $0.beginPage() }
        try place.files.add(source, to: place.subject)
        let file = try #require(place.files.contents(of: place.subject).documents.first)
        let model = try open(file)
        model.record(ink(at: 200), for: .page(0))
        model.save()
        let renamed = try place.files.rename(file, to: "Lecture 1", of: place.subject)
        #expect(place.files.contents(of: place.subject).documents == [renamed])
        #expect(written(try open(renamed)) == [200])
        #expect(!FileManager.default.fileExists(atPath: model.folder.url.path))
    }

    /// Notes of the first versions were one file with one page without an end.
    @Test func anOldNoteBecomesANotebookWithTheSameInk() throws {
        let folder = place.subject.url.appending(path: "Notes", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let long = PKDrawing(strokes: ink(at: 100).strokes + ink(at: 5000).strokes).dataRepresentation()
        for (name, data) in [("Empty", Data()), ("Long", long), ("Short", ink(at: 400).dataRepresentation()), ("Broken", Data("no ink".utf8))] {
            try data.write(to: folder.appending(path: "\(name).amginote"))
        }
        let old = place.files.contents(of: place.subject).notebooks
        #expect(old.map(\.name) == ["Broken", "Empty", "Long", "Short"])

        #expect(throws: SubjectFileError.self) { try place.files.upgraded(old[0]) }
        #expect(try Data(contentsOf: old[0].url) == Data("no ink".utf8))

        let new = try old.dropFirst().map(place.files.upgraded)
        #expect(place.files.contents(of: place.subject).notebooks.map(\.name) == ["Broken", "Empty", "Long", "Short"])
        #expect(new.allSatisfy { $0.url.pathExtension == "amginotebook" })
        #expect(written(try open(new[0])) == [nil])
        let model = try open(new[1])
        #expect(model.pageCount == 1)
        #expect(model.layout.pages[0].height > 5000)
        #expect(model.folder.ink(model.key(of: 0)) == long)
        // On its old lines, and it grows on.
        #expect((PaperPrint(try #require(model.index.notebook).paper, size: DocumentExport.sheet).lines[0].from.y - 36).magnitude < 0.01)
        let height = model.layout.pages[0].height
        model.record(ink(at: height - 50), for: model.key(of: 0))
        model.contentChanged(on: 0)
        #expect(model.layout.pages[0].height > height)
        #expect(written(try open(new[2])) == [400])
    }

    @Test func aNotebookWithoutItsListStillShowsItsPages() throws {
        let model = try notebook()
        model.addPage(after: 0)
        model.record(ink(at: 100), for: model.key(of: 0))
        model.record(ink(at: 200), for: model.key(of: 1))
        model.save()
        try Data("{".utf8).write(to: model.folder.url.appending(path: "index.json"))
        let again = try open(model.file)
        #expect(Set(written(again)) == [100, 200])
    }

    // MARK: Pages

    @Test func theNextPageIsThereWhenTheLastOneIsFull() throws {
        let model = try notebook()
        model.record(ink(at: 300), for: model.key(of: 0))
        model.contentChanged(on: 0)
        #expect(model.pageCount == 1)
        model.record(ink(at: 1200), for: model.key(of: 0))
        model.contentChanged(on: 0)
        model.contentChanged(on: 0)
        #expect(model.pageCount == 2)
        model.changeNotebook { $0.growsByItself = false }
        model.record(ink(at: 1200), for: model.key(of: 1))
        model.contentChanged(on: 1)
        #expect(model.pageCount == 2)
    }

    @Test func pagesTakeTheirWritingAlong() throws {
        let model = try notebook()
        for _ in 0..<3 { model.addPage(after: model.pageCount - 1) }
        for page in 0..<4 { model.record(ink(at: CGFloat(page + 1) * 100), for: model.key(of: page)) }
        model.cover(Piece(page: 2, rect: CGRect(x: 1, y: 1, width: 50, height: 50)))
        model.addDerivation(page: 3, rect: CGRect(x: 1, y: 1, width: 50, height: 50))
        model.toggleBookmark(1)

        model.movePages([3], before: 0)
        #expect(written(model) == [400, 100, 200, 300])
        #expect(model.openDerivation?.page == 0)
        #expect(model.index.covers.map(\.page) == [3])
        #expect(model.index.bookmarks == [2])

        model.copyPages([3])
        #expect(written(model) == [400, 100, 200, 300, 300])
        #expect(model.index.covers.map(\.page) == [3, 4])
        // The copy is on its own.
        model.record(ink(at: 900), for: model.key(of: 4))
        #expect(written(model) == [400, 100, 200, 300, 900])

        let ids = model.deletePages([0, 2])
        #expect(written(model) == [100, 300, 900])
        #expect(model.openDerivation == nil)
        #expect(model.index.derivations.isEmpty && model.index.bookmarks.isEmpty)
        // Also after closing the notebook.
        let again = try open(model.file)
        #expect(again.index.notebook?.deleted.count == 2)
        again.restorePages(ids)
        #expect(written(again) == [400, 100, 200, 300, 900])
        #expect(again.index.derivations.map(\.page) == [0])
        #expect(again.index.bookmarks == [2])
    }

    @Test func aDeletedPageGoesForGoodAfterAMonth() throws {
        let model = try notebook()
        model.addPage(after: 0)
        model.record(ink(at: 100), for: model.key(of: 0))
        model.record(ink(at: 200), for: model.key(of: 1))
        let key = model.key(of: 0)
        model.deletePages([0])
        var index = model.folder.loadNotebook()
        model.folder.dropOldPages(of: &index, now: .now.addingTimeInterval(20 * 86_400))
        #expect(model.folder.ink(key) != nil)
        model.folder.dropOldPages(of: &index, now: .now.addingTimeInterval(40 * 86_400))
        #expect(model.folder.ink(key) == nil)
        #expect(index.notebook?.deleted.isEmpty == true)
        #expect(written(try open(model.file)) == [200])
    }

    @Test func aNotebookAlwaysHasAPage() throws {
        let model = try notebook()
        model.record(ink(at: 100), for: model.key(of: 0))
        model.deletePages([0])
        #expect(written(model) == [nil])
        #expect(model.currentPage == 0)
        model.dropDeletedPages(Set(try #require(model.index.notebook).deleted.map(\.id)))
        #expect(model.index.notebook?.deleted.isEmpty == true)
        // Not in the older writing either.
        let left = try FileManager.default.subpathsOfDirectory(atPath: model.folder.url.path)
        #expect(!left.contains { $0.hasSuffix(".ink") }, "\(left)")
    }

    @Test func aLongerPageLosesOnlyItsEmptyEnd() throws {
        let model = try notebook()
        model.addSpace(below: 0)
        model.addSpace(below: 0)
        #expect(model.layout.pages[0].height == NotebookPage.sheetHeight + 800)
        model.record(ink(at: 1600), for: model.key(of: 0))
        #expect(model.isStretched(0))
        model.setStretched(0, false)
        #expect(model.layout.pages[0].height > 1600 && model.layout.pages[0].height < 1800)
        model.record(PKDrawing(), for: model.key(of: 0))
        model.setStretched(0, false)
        #expect(model.layout.pages[0].height == NotebookPage.sheetHeight && !model.isStretched(0))
    }

    // MARK: Paper

    @Test func paperIsForOnePageForAllOrForTheNextOnes() throws {
        let model = try notebook()
        model.addPage(after: 0)
        model.addPage(after: 1)
        let before = try #require(model.index.notebook)
        var cream = Paper()
        cream.tint = .cream
        func tints() -> [PaperTint] { model.index.notebook?.pages.map(\.paper.tint) ?? [] }

        model.setPaper(cream, for: .page, page: 1, from: before)
        #expect(tints() == [.white, .cream, .white])
        #expect(model.index.notebook?.paper.tint == .white)
        model.setPaper(cream, for: .notebook, page: 1, from: before)
        #expect(tints() == [.cream, .cream, .cream])
        // Another choice takes the last one back.
        model.setPaper(cream, for: .newPages, page: 1, from: before)
        #expect(tints() == [.white, .white, .white])
        model.addPage(after: 2)
        #expect(tints() == [.white, .white, .white, .cream])
    }

    @Test func pagesLookLikeTheirPaper() async throws {
        var paper = Paper()
        paper.pattern = .lines
        paper.tint = .cream
        paper.distance = 10
        let model = try notebook(.new(paper: paper))
        let image = try #require(await model.thumbnail(of: 0, pixels: 1000))
        #expect(image.size == CGSize(width: 1000, height: 1414))
        #expect(try colour(in: image, at: CGPoint(x: 500, y: 20)) == [0xFF, 0xF8, 0xE7])
        // A line is darker than the paper.
        let line = Int((10 * PaperPrint.millimetre).rounded(.down))
        #expect(try colour(in: image, at: CGPoint(x: 500, y: line))[0] < 0xF5)
    }

    /// Black ink on black paper would be lost.
    @Test func inkCanBeReadOnDarkPaper() async throws {
        var paper = Paper()
        paper.pattern = .empty
        let model = try notebook(.new(paper: paper))
        model.record(ink(at: 300), for: model.key(of: 0))
        let light = try #require(await model.thumbnail(of: 0, pixels: 1000))
        #expect(try colour(in: light, at: CGPoint(x: 400, y: 300))[0] < 80)
        paper.tint = .black
        model.setPaper(paper, for: .page, page: 0, from: try #require(model.index.notebook))
        let dark = try #require(await model.thumbnail(of: 0, pixels: 1000))
        #expect(try colour(in: dark, at: CGPoint(x: 400, y: 300))[0] > 170)
        #expect(try colour(in: dark, at: CGPoint(x: 400, y: 700))[0] < 60)
    }

    // MARK: Printed pages

    @Test func aPictureAndAPDFBecomePages() async throws {
        let model = try notebook()
        let red = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200)).image {
            UIColor.red.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        }
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).pdfData { context in
            for _ in 0..<3 { context.beginPage() }
        }
        try model.addPages(from: [
            PickedPage(name: "Photo", data: try #require(red.pngData())), PickedPage(name: "Slides", data: pdf),
        ], after: 0)
        #expect(model.pageCount == 5)
        #expect(model.layout.pages.map { $0.height.rounded() } == [1414, 501, 563, 563, 563])
        let image = try #require(await model.thumbnail(of: 1, pixels: 500))
        let shown = try colour(in: image, at: CGPoint(x: 250, y: 100))
        #expect(shown[0] > 200 && shown[1] < 60)

        // What can't be read adds nothing.
        #expect(throws: SubjectFileError.self) { try model.addPages(from: [PickedPage(name: "Text", data: Data("x".utf8))], after: 0) }
        #expect(model.pageCount == 5)

        // A copy shares the file, so it stays until both are gone.
        model.copyPages([1])
        let file = try #require(model.index.notebook?.pages[1].print?.file)
        let path = model.folder.url.appending(path: file).path
        for page in [2, 1] {
            #expect(FileManager.default.fileExists(atPath: path))
            model.dropDeletedPages(model.deletePages([page]))
        }
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test func anotherTemplateNeverCutsTheWriting() throws {
        let model = try notebook()
        model.addSpace(below: 0)
        model.record(ink(at: 1700), for: model.key(of: 0))
        model.setPrint(NotebookPage(paper: .made(for: .cornell, like: Paper())), on: 0)
        #expect(model.index.notebook?.pages[0].paper.template == .cornell)
        #expect(model.layout.pages[0].height > 1700)
        #expect(written(model) == [1700])
        model.setPrint(NotebookPage(paper: Paper(), print: .init(file: "x.pdf", page: 0), height: 560), on: 0)
        #expect(model.layout.pages[0].height > 1700)
        #expect(model.layout.slides[0].height == 560)
    }

    @Test func ownTemplatesAreFiles() throws {
        let files = TemplateFiles(root: place.url.appending(path: "Templates", directoryHint: .isDirectory))
        #expect(files.all().isEmpty)
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { $0.beginPage() }
        let first = try files.add(pdf, name: "Lab")
        try files.add(pdf, name: "Lab")
        #expect(files.all().map { $0.deletingPathExtension().lastPathComponent } == ["Lab", "Lab 2"])
        #expect(throws: SubjectFileError.self) { try files.add(Data("x".utf8), name: "Bad") }
        try files.delete(first)
        #expect(files.all().count == 1)
    }

    // MARK: PDF

    @Test func theNewPDFHasEveryPageOnItsPaper() async throws {
        let model = try notebook(.new(paper: .made(for: .cornell, like: Paper())))
        model.addPage(after: 0)
        model.record(ink(at: 300), for: model.key(of: 1))
        let pdf = try #require(PDFDocument(url: try await model.export()))
        #expect(pdf.pageCount == 2)
        #expect(pdf.page(at: 0)?.string?.contains("Questions") == true)
        #expect(try #require(PDFDocument(url: try await model.export([1]))).pageCount == 1)
    }

    @Test func aLongPageBecomesManySheets() async throws {
        let model = try notebook()
        for _ in 0..<27 { model.addSpace(below: 0) }
        model.record(PKDrawing(strokes: stride(from: 100.0, to: 12_000, by: 400).flatMap { ink(at: $0).strokes }), for: model.key(of: 0))
        let pdf = try #require(PDFDocument(url: try await model.export()))
        #expect((8...10).contains(pdf.pageCount))
        #expect(try #require(pdf.page(at: 0)).bounds(for: .mediaBox).height < 1100)
    }

    // MARK: Screen

    @Test func theScreenFollowsPagesThatMove() throws {
        let model = try notebook()
        for _ in 0..<2 { model.addPage(after: model.pageCount - 1) }
        for page in 0..<3 { model.record(ink(at: CGFloat(page + 1) * 100), for: model.key(of: page)) }
        model.show(page: 0)
        func content() -> DocumentPages.Content {
            DocumentPages.Content(
                layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: .write,
                liftedCovers: [], target: model.target, allowsFinger: false, accent: Color(uiColor: .systemBlue)
            )
        }
        let view = DocumentPagesView(model: model, content: content())
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        func shown(_ page: Int) -> CGFloat? { view.pages[page].map { $0.canvas.drawing.bounds.midY.rounded() } }
        #expect(shown(0) == 100 && shown(1) == 200)

        model.movePages([1], before: 0)
        view.show(content())
        #expect(shown(0) == 200 && shown(1) == 100)
        model.deletePages([0])
        view.show(content())
        #expect(shown(0) == 100 && shown(1) == 300)
        #expect(view.pages[2] == nil)

        // Dark paper turns the page and its ink, but not the ink itself.
        var dark = Paper()
        dark.tint = .black
        let ink = model.drawing(for: model.key(of: 0)).dataRepresentation()
        model.setPaper(dark, for: .notebook, page: 0, from: try #require(model.index.notebook))
        view.show(content())
        #expect(view.pages[0]?.canvas.isOnDarkPaper == true)
        #expect(view.pages[0]?.backgroundColor == PaperTint.black.color)
        #expect(model.drawing(for: model.key(of: 0)).dataRepresentation() == ink)
    }

    @Test func aPulledPageIsNotAnyText() {
        let id = UUID()
        #expect(PageDrag.id(PageDrag.text(for: .sheet(id))) == id)
        #expect(PageDrag.id("Some text") == nil)
        #expect(PageDrag.id(PageDrag.text(for: .page(3))) == nil)
    }
}
