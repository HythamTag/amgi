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
@Suite("Boards", .serialized)
struct BoardTests {
    private let place: Place

    private final class Place {
        let url = URL.temporaryDirectory.appending(path: "BoardTests-\(UUID().uuidString)", directoryHint: .isDirectory)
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

    private func open(_ file: SubjectFile) throws -> DocumentModel {
        let defaults = try #require(UserDefaults(suiteName: "BoardTests.\(UUID().uuidString)"))
        return DocumentModel(
            file: file, folder: place.files.writing(on: file, of: place.subject),
            tools: WritingTools(defaults: defaults, supportsPencil: true), subject: place.subject.id
        )
    }

    private func board(_ name: String = "Ideas") throws -> DocumentModel {
        try open(try place.files.createNotebook(name, .board(), in: place.subject))
    }

    private func ink(at start: CGPoint, length: CGFloat = 400) -> PKDrawing {
        let points = (0...10).map { step in
            PKStrokePoint(
                location: CGPoint(x: start.x + CGFloat(step) * length / 10, y: start.y), timeOffset: Double(step) * 0.01,
                size: CGSize(width: 8, height: 8), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)])
    }

    private func content(of model: DocumentModel) -> DocumentPages.Content {
        DocumentPages.Content(
            layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: model.mode,
            liftedCovers: [], chosenItem: model.chosenItem, typing: model.typing, target: model.target, allowsFinger: false,
            accent: Color(uiColor: .systemBlue)
        )
    }

    private func screen(of model: DocumentModel, width: CGFloat = 1032) -> DocumentPagesView {
        let view = DocumentPagesView(model: model, content: content(of: model))
        view.frame = CGRect(x: 0, y: 0, width: width, height: 1000)
        view.layoutIfNeeded()
        return view
    }

    /// The middle of the screen on the paper.
    private func middle(_ view: DocumentPagesView) -> CGPoint {
        let page = view.pages[0]?.frame.width ?? 1, scale = page / view.pages.values.map(\.paperWidth).reduce(1, max)
        return CGPoint(x: view.scrollView.bounds.midX / scale, y: view.scrollView.bounds.midY / scale)
    }

    // MARK: Files

    @Test func aBoardIsOneFileThatIsNoNotebook() throws {
        let model = try board()
        #expect(model.isBoard && model.pageCount == 1)
        #expect(model.index.notebook?.pages[0].paper.pattern == .dots)
        let files = place.files.contents(of: place.subject).notebooks
        #expect(files.map(\.name) == ["Ideas"])
        #expect(files[0].isBoard && files[0].isNotebook)
        let renamed = try place.files.rename(files[0], to: "Plan", of: place.subject)
        #expect(renamed.isBoard)
        #expect(try open(renamed).isBoard)
    }

    @Test func aBoardWithoutItsListIsStillABoard() throws {
        let model = try board()
        model.record(ink(at: CGPoint(x: 6000, y: 6000)), for: model.key(of: 0))
        model.save()
        try FileManager.default.removeItem(at: model.folder.url.appending(path: "index.json"))
        let again = try open(model.file)
        #expect(again.isBoard)
        #expect(again.contentRect != nil)
    }

    // MARK: Paper

    @Test func itGrowsWhereSomeoneWrites() throws {
        let model = try board()
        let size = model.layout.size
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 6000, y: 6000)))
        model.endTyping()
        #expect(model.layout.size == size)
        model.record(ink(at: CGPoint(x: size.width - 900, y: 6000)), for: model.key(of: 0))
        model.contentChanged(on: 0)
        #expect(model.layout.size.width > size.width && model.layout.size.height == size.height)
        #expect(model.pageCount == 1)
    }

    @Test func aPictureOnItIsNotAsLargeAsTheBoard() {
        let rect = PageItem.rect(for: CGSize(width: 5000, height: 3000), around: CGPoint(x: 6000, y: 6000), on: CGRect(x: 0, y: 0, width: 12_000, height: 12_000))
        #expect(rect.width <= 600)
    }

    // MARK: Screen

    @Test func itOpensWhereItWasLeft() throws {
        let model = try board()
        let first = screen(of: model)
        #expect((middle(first).x - 6000).magnitude < 2 && (middle(first).y - 6000).magnitude < 2)
        model.boardShows(BoardView(center: CGPoint(x: 3000, y: 8000), zoom: 0.5))
        model.save()
        let again = try open(model.file)
        #expect(again.boardView == BoardView(center: CGPoint(x: 3000, y: 8000), zoom: 0.5))
        let second = screen(of: again)
        #expect((middle(second).x - 3000).magnitude < 2 && (middle(second).y - 8000).magnitude < 2)
        // Turning the iPad keeps the middle where it is.
        second.frame.size = CGSize(width: 700, height: 1300)
        second.layoutIfNeeded()
        #expect((middle(second).x - 3000).magnitude < 3 && (middle(second).y - 8000).magnitude < 3)
    }

    @Test func whatIsFarAwayNeedsNoPicture() throws {
        let model = try board()
        model.boardShows(BoardView(center: CGPoint(x: 6000, y: 6000), zoom: 1))
        model.addWords("near", at: PageSpot(page: 0, point: CGPoint(x: 6000, y: 6000)))
        model.addWords("far", at: PageSpot(page: 0, point: CGPoint(x: 1000, y: 1000)))
        let view = screen(of: model)
        let shown = try #require(view.pages[0]).subviews.compactMap { $0 as? PageItemView }.filter { !$0.isHidden }
        #expect(shown.map(\.item.text?.plain) == ["near"])
        // Searching for it goes there.
        let hit = try #require(model.find("far").first)
        model.show(page: hit.page, rect: hit.rect)
        view.show(content(of: model))
        #expect((middle(view).x - (hit.rect?.midX ?? 0)).magnitude < 3)
    }

    @Test func scrollingAwayFromTypedWordsStaysThere() throws {
        let model = try board()
        model.addText(at: PageSpot(page: 0, point: CGPoint(x: 6000, y: 6000)))
        let view = screen(of: model)
        view.scrollView.contentOffset = CGPoint(x: 2000, y: 2000)
        let place = view.scrollView.contentOffset
        model.boardShows(BoardView(center: middle(view), zoom: 1))
        view.show(content(of: model))
        #expect(view.scrollView.contentOffset == place)
    }

    @Test func thePatternIsMadeOfAFewLayersOnly() throws {
        let view = screen(of: try board())
        let paper = try #require(view.pages[0]?.subviews.compactMap { $0 as? BoardPaperView }.first)
        #expect((paper.layer.sublayers?.count ?? 0) == 1)
        #expect(paper.frame.width < 1032 * 2.5 && paper.frame.contains(CGRect(origin: view.scrollView.contentOffset, size: view.bounds.size)))
    }

    // MARK: Pictures and PDF

    @Test func theNewPDFHasOnlyWhatIsOnTheBoard() async throws {
        let model = try board()
        model.addWords("one end", at: PageSpot(page: 0, point: CGPoint(x: 5000, y: 6000)))
        model.addWords("the other end", at: PageSpot(page: 0, point: CGPoint(x: 8000, y: 7000)))
        model.record(ink(at: CGPoint(x: 5000, y: 6500), length: 3000), for: model.key(of: 0))
        let pdf = try #require(PDFDocument(url: try await model.export()))
        let page = try #require(pdf.page(at: 0)), size = page.bounds(for: .mediaBox).size
        #expect(pdf.pageCount == 1)
        #expect(page.string?.contains("one end") == true && page.string?.contains("the other end") == true)
        #expect(size.width > 2300 && size.width < 3000 && size.height < 1200)
    }

    @Test func itsTileShowsWhatIsOnIt() async throws {
        let model = try board()
        #expect(await PageRenderer().lastPage(of: model.file, in: model.folder, pixels: 300) != nil)
        model.record(ink(at: CGPoint(x: 9000, y: 2000)), for: model.key(of: 0))
        model.save()
        let picture = try #require(await PageRenderer().lastPage(of: model.file, in: model.folder, pixels: 300))
        #expect(picture.size.width == 300 && picture.size.height > 100 && picture.size.height < 400)
    }

    /// Ink waits for a thread that all tasks share, so none of those may be
    /// drawing: a folder full of handwriting would stop the whole app.
    @Test(.timeLimit(.minutes(1))) func aFolderFullOfHandwritingIsDrawnAtOnce() async throws {
        let model = try board()
        model.record(ink(at: CGPoint(x: 9000, y: 2000)), for: model.key(of: 0))
        model.save()
        let file = model.file, folder = model.folder
        let drawn = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
            for _ in 0..<40 {
                group.addTask { await PageRenderer(isForTile: true).lastPage(of: file, in: folder, pixels: 300) != nil }
            }
            var drawn = 0
            for await isThere in group where isThere { drawn += 1 }
            return drawn
        }
        #expect(drawn == 40)
    }

    @Test func linesAreMadeOnlyWhereTheyAreSeen() {
        let size = CGSize(width: 12_000, height: 12_000), part = CGRect(x: 5000, y: 5000, width: 400, height: 300)
        let few = PaperPrint(.board, size: size, part: part)
        #expect(few.dots.count < 500)
        let whole = PaperPrint(.board, size: CGSize(width: 1000, height: 1414))
        #expect(PaperPrint(.board, size: CGSize(width: 1000, height: 1414), part: CGRect(x: -50, y: -50, width: 2000, height: 2000)) .dots == whole.dots)
        // The same dots as on the whole paper.
        let near = PaperPrint(.board, size: CGSize(width: 1000, height: 1414), part: CGRect(x: 200, y: 200, width: 300, height: 300)).dots
        #expect(!near.isEmpty && Set(near.map(\.x)).isSubset(of: Set(whole.dots.map(\.x))))
    }
}

private extension PageView {
    var paperWidth: CGFloat { NotebookPage.boardSide }
}
