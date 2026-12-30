import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import Testing
import UIKit
import AnkiKit
import Theme
@testable import Handwriting
@testable import SubjectsFeature

/// Pages of someone's own between those of a PDF. The file never changes.
@MainActor
@Suite("Own pages in a PDF", .serialized)
struct OwnPageTests {
    private let place: Place

    /// A folder that is gone after the test.
    private final class Place {
        let url = URL.temporaryDirectory.appending(path: "OwnPageTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        let files: SubjectFiles
        let subject: Subject

        init() throws {
            files = SubjectFiles(root: url.appending(path: "Subjects", directoryHint: .isDirectory))
            _ = try files.subjects()
            subject = try files.create("RL")
        }

        deinit { try? FileManager.default.removeItem(at: url) }

        /// Slides with a line of text each.
        func makePDF(_ name: String, pages: Int) throws -> SubjectFile {
            let target = subject.url.appending(path: "\(name).pdf"), slide = CGRect(x: 0, y: 0, width: 960, height: 540)
            try UIGraphicsPDFRenderer(bounds: slide).writePDF(to: target) { context in
                for page in 1...pages {
                    context.beginPage()
                    "This is slide \(page)".draw(at: CGPoint(x: 96, y: 270), withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
                }
            }
            return SubjectFile(url: target, folder: "")
        }
    }

    init() throws { place = try Place() }

    // MARK: Helpers

    private func open(_ file: SubjectFile) throws -> DocumentModel {
        let tools = WritingTools(defaults: try #require(UserDefaults(suiteName: "OwnPageTests.\(UUID().uuidString)")), supportsPencil: true)
        return DocumentModel(file: file, folder: place.files.writing(on: file, of: place.subject), tools: tools)
    }

    private func lecture(pages: Int = 3) throws -> DocumentModel { try open(place.makePDF("Lecture", pages: pages)) }

    private func ink(at y: CGFloat) -> PKDrawing {
        let points = (0...10).map { step in
            PKStrokePoint(
                location: CGPoint(x: 200 + CGFloat(step) * 40, y: y), timeOffset: Double(step) * 0.01,
                size: CGSize(width: 8, height: 8), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: path)])
    }

    private func names(_ model: DocumentModel) -> [String] { model.layout.order.map { model.index.name(of: $0) } }

    @Test func aReplacedEditorCannotChangeOrEndAnEdit() throws {
        let model = try lecture()
        model.addText(at: PageSpot(page: 0, point: CGPoint(x: 240, y: 120)))
        model.typed(TypedText(plain: "Original text"))
        let item = try #require(model.items(on: 0).first)
        let page = PageView(number: 0, model: model)
        page.place(at: .zero, paper: model.layout.paper(of: 0), slide: model.layout.slides[0], scale: 1)
        page.show(items: [item], chosen: nil, typing: model.typing, accent: .systemBlue)
        let old = try #require(page.subviews.compactMap { $0 as? ItemTextView }.first)

        model.type(in: item)
        old.onChange?(TypedText(plain: "From the old session"))
        old.onEnd?()
        #expect(model.item(item.id)?.text?.plain == "Original text")
        #expect(model.typing?.item == item.id)
        page.show(items: [item], chosen: nil, typing: model.typing, accent: .systemBlue)
        let current = try #require(page.subviews.compactMap { $0 as? ItemTextView }.first)
        #expect(current !== old)
    }

    @Test func anExistingTextBoxKeepsEditingWhenTheCanvasTakesFocus() async throws {
        let model = try lecture()
        model.addText(at: PageSpot(page: 0, point: CGPoint(x: 240, y: 120)))
        model.typed(TypedText(plain: "An existing answer"))
        model.endTyping()
        let item = try #require(model.items(on: 0).first)

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), page = PageView(number: 0, model: model)
        window.addSubview(page)
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let slide = model.layout.slides[0]
        page.place(at: .zero, paper: model.layout.paper(of: 0), slide: slide, scale: 1)

        model.type(in: item)
        page.show(items: [item], chosen: nil, typing: model.typing, accent: .systemBlue)
        let editor = try #require(page.subviews.compactMap { $0 as? ItemTextView }.first)
        for _ in 0..<20 where !editor.isFirstResponder { try await Task.sleep(for: .milliseconds(20)) }
        try #require(editor.isFirstResponder)
        let selection = NSRange(location: 3, length: 5)
        editor.selectedRange = selection

        // Simulate the focus handoff to a subview owned by PencilKit.
        let canvasInput = UITextField(frame: CGRect(x: 0, y: 0, width: 100, height: 32))
        page.canvas.addSubview(canvasInput)
        try #require(canvasInput.becomeFirstResponder())
        for _ in 0..<20 where !editor.isFirstResponder { try await Task.sleep(for: .milliseconds(20)) }
        #expect(editor.isFirstResponder)
        #expect(editor.selectedRange == selection)
        #expect(model.typing?.item == item.id)

        // Moving to a real field outside the drawing canvas still ends the edit.
        let otherInput = UITextField(frame: canvasInput.frame)
        window.addSubview(otherInput)
        try #require(otherInput.becomeFirstResponder())
        for _ in 0..<20 where model.typing != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.typing == nil)
        #expect(otherInput.isFirstResponder)
    }

    /// The height where something is written on a page.
    private func written(_ model: DocumentModel, _ page: Int) -> CGFloat? {
        let ink = model.drawing(for: model.key(of: page))
        return ink.strokes.isEmpty ? nil : ink.bounds.midY.rounded()
    }

    // MARK: Pages

    @Test func aNewPageLiesBehindItsSlide() throws {
        let model = try lecture(), before = try Data(contentsOf: model.file.url)
        model.addPage(after: 1)
        // The slides keep their numbers, and it stands between two of them.
        #expect(model.layout.order == [0, 1, 3, 2])
        #expect(names(model) == ["1", "2", "2a", "3"])
        #expect(model.target?.page == 3)
        let pages = model.layout.pages
        #expect(pages[1].maxY < pages[3].minY && pages[3].maxY < pages[2].minY)
        #expect(pages[3].size == CGSize(width: PaperLayout.pageWidth, height: NotebookPage.sheetHeight))
        #expect(model.printedCount == 3 && !model.isNotebook)

        model.pageBecameCurrent(3)
        #expect(model.pageTitle == "Page 2a of 3")
        #expect(model.currentSlide == 1)

        // Behind the page that is open, whichever kind it is.
        model.addPage(after: 3)
        model.addPage(after: 1)
        #expect(model.layout.order == [0, 1, 5, 3, 4, 2])
        #expect(names(model) == ["1", "2", "2a", "2b", "2c", "3"])
        model.save()
        #expect(try Data(contentsOf: model.file.url) == before)
        #expect(try open(model.file).layout == model.layout)
    }

    @Test func whatIsOnItComesBackWithIt() throws {
        let model = try lecture()
        model.addPage(after: 0)
        model.addPage(after: 2)
        model.record(ink(at: 100), for: model.key(of: 3))
        model.record(ink(at: 200), for: model.key(of: 4))
        model.record(ink(at: 300), for: model.key(of: 2))
        model.addDerivation(page: 3, rect: CGRect(x: 10, y: 10, width: 100, height: 40))
        model.toggleBookmark(3)
        model.pageBecameCurrent(3)

        let gone = model.deletePages([3])
        #expect(gone.count == 1)
        #expect(names(model) == ["1", "2", "3", "3a"])
        #expect(model.currentPage == 0)
        #expect(model.index.derivations.isEmpty && model.index.bookmarks.isEmpty)
        // Nobody gets its number, and a link to it leads to the slide in front.
        #expect(written(model, 4) == 200 && written(model, 2) == 300)
        model.show(page: 3)
        #expect(model.target?.page == 0)

        // Also after closing the file.
        model.save()
        let again = try open(model.file)
        #expect(again.index.deletedPages.map(\.number) == [3])
        again.restorePages(gone)
        #expect(names(again) == ["1", "1a", "2", "3", "3a"])
        #expect(written(again, 3) == 100)
        #expect(again.index.derivations.map(\.page) == [3])
        #expect(again.index.bookmarks == [3])
        #expect(again.target?.page == 3)
    }

    @Test func aPrintedPageCannotBeDeleted() throws {
        let model = try lecture()
        #expect(model.deletePages([0, 1]).isEmpty)
        #expect(names(model) == ["1", "2", "3"])
    }

    @Test func aDeletedOneGoesForGoodAfterAMonth() throws {
        let model = try lecture()
        model.addPage(after: 0)
        model.record(ink(at: 100), for: model.key(of: 3))
        let key = model.key(of: 3)
        model.deletePages([3])
        model.save()
        var index = model.folder.loadIndex()
        model.folder.dropOldPages(of: &index, now: .now.addingTimeInterval(20 * 86_400))
        #expect(model.folder.ink(key) != nil)
        model.folder.dropOldPages(of: &index, now: .now.addingTimeInterval(40 * 86_400))
        #expect(model.folder.ink(key) == nil && index.deletedPages.isEmpty)
    }

    @Test func aCopyIsOnItsOwn() throws {
        let model = try lecture()
        model.addPage(after: 0)
        model.record(ink(at: 100), for: model.key(of: 3))
        model.copyPages([3])
        #expect(names(model) == ["1", "1a", "1b", "2", "3"])
        model.record(ink(at: 500), for: model.key(of: 4))
        #expect(written(model, 3) == 100 && written(model, 4) == 500)
        // Slides are never copied.
        model.copyPages([0])
        #expect(names(model).count == 5)
    }

    @Test func itsPaperCanBeChosenAndIsKeptForTheNextOne() throws {
        let model = try lecture()
        model.addPage(after: 0)
        var cream = Paper()
        cream.tint = .cream
        model.setPaper(cream, for: .page, page: 3, from: Notebook())
        #expect(model.look(of: 3).tint == .cream)
        model.addPage(after: 3)
        #expect(model.look(of: 4).tint == .cream)
        // It can be longer, like a page of a notebook.
        model.setHeight(of: 4, to: NotebookPage.sheetHeight + 500)
        #expect(model.isStretched(4) && !model.isStretched(3))
        #expect(model.index.space.isEmpty)
    }

    /// The file keeps them, and nobody sees them until they come back.
    @Test func pagesOfThePDFCanBeHidden() throws {
        let model = try lecture(pages: 5), last = 4
        model.addPage(after: 1)
        let own = try #require(model.index.own?.numbers.first)
        model.pageBecameCurrent(1)
        #expect(model.canHide([1]) && !model.canHide([own]) && !model.canHide([]))
        #expect(model.canHide(Set(0...last)))
        model.setHidden([1, last], true)
        #expect(!model.layout.order.contains(1) && !model.layout.order.contains(last) && model.layout.order.contains(own))
        #expect(model.allPages.contains(1) && model.printedCount == last + 1)
        // Someone who was there is on the next one, and so is a link to it.
        #expect(model.currentPage == own && model.index.lastPage == own)
        model.show(page: last)
        #expect(model.target?.page != last)
        #expect(model.layout.pages[2].minY > model.layout.pages[0].maxY)
        #expect(model.makeExport().pages.count == model.layout.order.count)
        // It is written down, and files from before have none.
        let again = try JSONDecoder().decode(WritingIndex.self, from: JSONEncoder().encode(model.index))
        #expect(again.hidden == [1, last])
        #expect(try JSONDecoder().decode(WritingIndex.self, from: Data(#"{"lastPage":3}"#.utf8)).hidden.isEmpty)
        model.setHidden([1, last], false)
        #expect(model.layout.order == model.allPages && model.index.hidden.isEmpty)
    }

    @Test func paperBesideTheSlidesGoesOnBesideIt() async throws {
        let model = try lecture()
        model.addPage(after: 0)
        await model.setSide(SidePaper(left: 250, right: 500))
        let look = model.index.fullLook(of: 3, size: model.layout.slides[3], document: model.file.url, folder: model.folder.url)
        #expect(look.area == CGRect(x: -250, y: 0, width: 1750, height: NotebookPage.sheetHeight))
        // A slide is only as large as it is printed.
        let slide = model.index.fullLook(of: 0, size: model.layout.slides[0], document: model.file.url, folder: model.folder.url)
        #expect(slide.area.origin == .zero && slide.area.size == model.layout.slides[0])
    }

    // MARK: Older and newer files

    @Test func writingFromBeforeHasNoOwnPages() throws {
        let old = Data(#"{"derivations":[],"space":{},"lastPage":1,"bookmarks":[1]}"#.utf8)
        let index = try JSONDecoder().decode(WritingIndex.self, from: old)
        #expect(index.own == nil && index.bookmarks == [1])
        #expect(index.name(of: 1) == "2" && index.sheet(of: 1) == nil)
    }

    @Test func aLongerFileTakesTheNumbersItNeeds() throws {
        let model = try lecture()
        model.addPage(after: 1)
        model.record(ink(at: 100), for: model.key(of: 3))
        model.toggleBookmark(3)
        model.pageBecameCurrent(3)
        model.save()
        // Someone put a file with more pages in its place.
        _ = try place.makePDF("Lecture", pages: 6)
        let longer = try open(model.file)
        #expect(names(longer) == ["1", "2", "2a", "3", "4", "5", "6"])
        #expect(longer.layout.order == [0, 1, 6, 2, 3, 4, 5])
        #expect(written(longer, 6) == 100 && written(longer, 3) == nil)
        #expect(longer.index.bookmarks == [6] && longer.currentPage == 6)
    }

    @Test func aNewVersionTakesThemAlong() async throws {
        let old = try place.makePDF("Lecture 5", pages: 3), new = try place.makePDF("Lecture 5 2", pages: 5)
        let model = try open(old)
        model.addPage(after: 1)
        model.addPage(after: 2)
        model.record(ink(at: 100), for: model.key(of: 3))
        model.record(ink(at: 200), for: model.key(of: 4))
        model.toggleBookmark(4)
        model.save()
        #expect(place.files.writtenPages(of: old, in: place.subject).isEmpty)

        // The second page is the fourth one now, and the third one is gone.
        let version = NewVersion(old: old, new: new, isNumbered: true)
        let now = try await place.files.replace(version, pages: [0: 0, 1: 3], in: place.subject)
        let after = try open(now.new)
        #expect(names(after) == ["1", "2", "3", "4", "4a", "4b", "5"])
        #expect(after.layout.order == [0, 1, 2, 3, 5, 6, 4])
        #expect(written(after, 5) == 100 && written(after, 6) == 200)
        #expect(after.index.bookmarks == [6])
        // The old one keeps its own.
        #expect(names(try open(now.old)) == ["1", "2", "2a", "3", "3a"])
    }

    // MARK: Around it

    @Test func theNewPDFHasThemInTheirPlace() async throws {
        let model = try lecture()
        model.addPage(after: 0)
        model.record(ink(at: 100), for: model.key(of: 3))
        let pdf = try #require(PDFDocument(url: try await model.export()))
        #expect(pdf.pageCount == 4)
        #expect(pdf.page(at: 0)?.string?.contains("slide 1") == true)
        #expect(pdf.page(at: 1)?.string?.contains("slide") != true)
        #expect(pdf.page(at: 2)?.string?.contains("slide 2") == true)
        let sheet = try #require(pdf.page(at: 1)?.bounds(for: .mediaBox))
        #expect(sheet.height > sheet.width)
    }

    @Test func searchAndMarksGoFromTheFirstPageToTheLast() throws {
        let model = try lecture()
        model.addPage(after: 0)
        for page in [2, 3, 1] { model.addDerivation(page: page, rect: CGRect(x: 10, y: 10, width: 100, height: 40)) }
        #expect(model.index.sortedDerivations.map(\.page) == [3, 1, 2])
        #expect(model.index.marks.map(\.pageName) == ["1a", "2", "3"])
        model.addWords("my slide note", at: PageSpot(page: 3, point: CGPoint(x: 300, y: 300)))
        #expect(model.find("slide").map(\.page) == [0, 3, 1, 2])
    }

    @Test func aLinkFindsItsPage() throws {
        let model = try lecture()
        model.addPage(after: 1)
        let source = model.source(page: 3)
        #expect(source.pageName == "2a" && source.slide == 1)
        #expect(source.sheet == model.index.sheet(of: 3)?.id)
        // A printed page has the number that it always had.
        #expect(model.source(page: 2).pageName == "3" && model.source(page: 2).sheet == nil)
    }

    @Test func cardsStayWithTheirPage() throws {
        let model = try lecture()
        model.addPage(after: 1)
        let cards = [Int64(1), 2, 3].map { number in
            let note = NoteRecord(
                id: NoteID(number), guid: "", mid: NotetypeID(1), mod: 0, flds: "Question \(number)\u{1f}Answer", sfld: "", csum: 0
            )
            return SlideCard(note, lecture: nil)
        }
        let choices: [NoteID: CardLinks.Choice] = [
            NoteID(1): .slide(model.source(page: 3)), NoteID(2): .slide(model.source(page: 2)),
        ]
        func pages(_ own: [UUID: Int]) -> [Int: [NoteID]] {
            SortedCards(
                cards, of: model.file, in: place.subject.id, identity: model.index.id, pageCount: 3, own: own,
                lectures: LectureFiles([model.file]), choices: choices
            ).pages
        }
        #expect(pages(model.index.sheetPages) == [3: [NoteID(1)], 2: [NoteID(2)]])
        // On a map it belongs to the slide in front.
        #expect(pages(model.index.sheetPages.mapValues(model.index.slide)) == [1: [NoteID(1)], 2: [NoteID(2)]])
        // The page is gone, and the card is not on another one.
        model.deletePages([3])
        #expect(pages(model.index.sheetPages) == [2: [NoteID(2)]])
    }
}
