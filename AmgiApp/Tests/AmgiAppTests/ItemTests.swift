import CoreGraphics
import Foundation
import PDFKit
import PencilKit
import SwiftUI
import Testing
import Theme
import UIKit
@testable import SubjectsFeature

/// Typed words, sticky notes, formulas and pictures on pages.
@MainActor
@Suite("Things on a page", .serialized)
struct ItemTests {
    private let place: Place

    private final class Place {
        let url = URL.temporaryDirectory.appending(path: "ItemTests-\(UUID().uuidString)", directoryHint: .isDirectory)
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

    private func open(_ file: SubjectFile) throws -> DocumentModel {
        let defaults = try #require(UserDefaults(suiteName: "ItemTests.\(UUID().uuidString)"))
        return DocumentModel(
            file: file, folder: place.files.writing(on: file, of: place.subject),
            tools: WritingTools(defaults: defaults, supportsPencil: true), subject: place.subject.id
        )
    }

    private func notebook(_ name: String = "Proofs") throws -> DocumentModel {
        try open(try place.files.createNotebook(name, in: place.subject))
    }

    private func again(_ model: DocumentModel) throws -> DocumentModel {
        model.save()
        #expect(model.saveError == nil)
        return try open(model.file)
    }

    private func picture(_ colour: UIColor, width: CGFloat = 200, height: CGFloat = 100) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// A black bar as a PDF, instead of a real formula.
    private func formula(_ size: CGSize = CGSize(width: 320, height: 64)) -> Data {
        UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size)).pdfData { context in
            context.beginPage()
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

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

    private func type(_ words: String, in model: DocumentModel) {
        model.typed(TypedText(plain: words))
        model.endTyping()
    }

    private func screen(of model: DocumentModel) -> DocumentPagesView {
        let view = DocumentPagesView(model: model, content: content(of: model))
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        return view
    }

    private func content(of model: DocumentModel) -> DocumentPages.Content {
        DocumentPages.Content(
            layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: model.mode,
            liftedCovers: [], chosenItem: model.chosenItem, typing: model.typing, target: model.target, allowsFinger: false,
            accent: Color(uiColor: .systemBlue)
        )
    }

    // MARK: Words

    @Test func typedWordsStayOnTheirPage() throws {
        let model = try notebook()
        model.addText(at: PageSpot(page: 0, point: CGPoint(x: 400, y: 300)))
        #expect(model.typing != nil)
        type("A baseline\nhas no bias", in: model)
        #expect(model.typing == nil)
        let item = try #require(try again(model).items(on: 0).first)
        #expect(item.text?.plain == "A baseline\nhas no bias")
        #expect(item.rect.height > 2 * PageItem.padding + 40)
    }

    @Test func aBoxWithoutWordsIsNothingButANoteIs() throws {
        let model = try notebook()
        model.addText()
        model.endTyping()
        #expect(model.index.items.isEmpty)
        model.addNote()
        model.endTyping()
        #expect(model.index.items.count == 1)
        #expect(model.index.items[0].noteTint == .yellowNote)
    }

    @Test func wordsAtTheEndOfAPageAreNeverCutOff() throws {
        let model = try notebook()
        let height = model.layout.pages[0].height
        model.addText(at: PageSpot(page: 0, point: CGPoint(x: 400, y: height - 20)))
        type("one\ntwo\nthree\nfour\nfive", in: model)
        #expect(model.items(on: 0)[0].rect.maxY <= height)
        #expect(model.layout.pages[0].height == height)

        model.addText(at: PageSpot(page: 0, point: CGPoint(x: 400, y: 100)))
        type(Array(repeating: "line", count: 90).joined(separator: "\n"), in: model)
        #expect(model.items(on: 0)[1].rect.maxY <= model.layout.pages[0].height)
        #expect(model.layout.pages[0].height > height)
    }

    /// The lines on screen break where they break in a picture or a PDF.
    @Test func linesBreakTheSameAtEveryZoom() {
        let text = TypedText(plain: "The gradient of the expected return does not change when a function of the state is taken away from it.")
        func lines(_ scale: CGFloat) -> CGFloat {
            text.attributed(scale: scale, colour: .black).boundingRect(
                with: CGSize(width: 436 * scale, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
            ).height / scale
        }
        for scale in [0.6, 1.032, 1.366, 2.7, 5] { #expect(abs(lines(scale) - lines(1)) < 6) }
    }

    @Test func aTextFieldKnowsItsLook() throws {
        var text = TypedText(lines: [
            .init(style: .heading, parts: [.init(text: "Why?")]),
            .init(style: .bullet, parts: [.init(text: "less "), .init(text: "variance", isBold: true)]),
            .init(style: .number, parts: [.init(text: "first", isItalic: true)]), .init(style: .number, parts: [.init(text: "second")]),
            .init(parts: [.init(text: "the end")]),
        ])
        for font in TypedText.Font.allCases {
            text.font = font
            let shown = text.attributed(scale: 1.3, colour: .black)
            #expect(shown.string == text.shown)
            #expect(TypedText(shown, like: text, scale: 1.3) == text)
        }
        let field = ItemTextView(text, colour: .black, scale: 1.3)
        #expect(field.value == text)
        #expect(field.text == text.shown)
    }

    @Test func theFieldKeepsListsGoingAndTakesBackSteps() throws {
        let field = ItemTextView(TypedText(lines: [.init(style: .bullet, parts: [.init(text: "one")])]), colour: .black, scale: 1)
        let end = NSRange(location: field.textStorage.length, length: 0)
        #expect(!field.textView(field, shouldChangeTextIn: end, replacementText: "\n"))
        #expect(field.value.lines.map(\.style) == [.bullet, .bullet])
        // Return in the empty line ends the list.
        #expect(!field.textView(field, shouldChangeTextIn: NSRange(location: field.textStorage.length, length: 0), replacementText: "\n"))
        #expect(field.value.lines.map(\.style) == [.bullet, .text])
        field.undoTyping()
        field.undoTyping()
        #expect(field.value.plain == "one")
        field.redoTyping()
        #expect(field.value.lines.count == 2)
    }

    // MARK: Undo

    @Test func everyChangeCanBeTakenBack() throws {
        let model = try notebook()
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.history = { _ in undo }
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        step { model.addText(at: PageSpot(page: 0, point: CGPoint(x: 300, y: 300))); type("first", in: model) }
        let first = try #require(model.index.items.first)
        step { model.change(first.moved(by: CGSize(width: 100, height: 50), on: CGSize(width: 1000, height: 1414))) }
        #expect(model.index.items[0].rect.minX == first.rect.minX + 100)
        step { model.duplicate(model.index.items[0]) }
        step { model.delete(model.index.items[0]) }
        #expect(model.index.items.count == 1)
        undo.undo()
        #expect(model.index.items.count == 2)
        undo.undo()
        undo.undo()
        #expect(model.index.items == [first])
        undo.undo()
        #expect(model.index.items.isEmpty)
        undo.redo()
        #expect(model.index.items == [first])
    }

    // MARK: Pages

    @Test func pagesTakeTheirThingsAlong() throws {
        let model = try notebook()
        model.addPage(after: 0)
        model.addPage(after: 1)
        for (page, words) in ["a", "b", "c"].enumerated() {
            model.addWords(words, at: PageSpot(page: page, point: CGPoint(x: 300, y: 300)))
        }
        func words() -> [String] { (0..<model.pageCount).map { model.items(on: $0).compactMap { $0.text?.plain }.joined() } }
        #expect(words() == ["a", "b", "c"])
        model.movePages([2], before: 0)
        #expect(words() == ["c", "a", "b"])
        model.copyPages([1])
        #expect(words() == ["c", "a", "a", "b"])
        #expect(Set(model.index.items.map(\.id)).count == 4)
        let gone = model.deletePages([0, 3])
        #expect(words() == ["a", "a"])
        #expect(try again(model).index.notebook?.deleted.flatMap(\.items).count == 2)
        model.restorePages(gone)
        #expect(Set(words()) == ["a", "b", "c"])
    }

    @Test func typedWordsAreFound() throws {
        let model = try notebook()
        #expect(!model.canSearch)
        model.addPage(after: 0)
        model.addWords("Bellman equation", at: PageSpot(page: 1, point: CGPoint(x: 300, y: 300)))
        #expect(model.canSearch)
        #expect(model.find("bellman").map(\.page) == [1])
        #expect(model.find("hessian").isEmpty)
    }

    // MARK: Formulas and pictures

    @Test func aFormulaKeepsItsSizeWhenItChanges() throws {
        let model = try notebook()
        try model.addFormula("x^2", picture: formula(), size: CGSize(width: 320, height: 64), at: PageSpot(page: 0, point: CGPoint(x: 500, y: 500)))
        let item = try #require(model.index.items.first)
        #expect(abs(item.rect.width - 200) < 0.5 && abs(item.rect.height - 40) < 0.5)
        var large = item
        large.rect.size = CGSize(width: 400, height: 80)
        model.change(large)
        try model.change(large, to: "x^2+y^2", picture: formula(CGSize(width: 480, height: 64)), size: CGSize(width: 480, height: 64))
        let new = try #require(model.index.items.first)
        #expect(abs(new.rect.width - 600) < 1 && abs(new.rect.height - 80) < 1)
        // Undo may still need the old picture.
        #expect(FileManager.default.fileExists(atPath: model.folder.url.appending(path: try #require(item.file)).path))
    }

    @Test func thingsAreInPicturesAndInTheNewPDF() async throws {
        let model = try notebook()
        try model.addPicture(picture(.systemRed), name: "Red", at: PageSpot(page: 0, point: CGPoint(x: 300, y: 300)))
        try model.addFormula("x", picture: formula(), size: CGSize(width: 320, height: 64), at: PageSpot(page: 0, point: CGPoint(x: 700, y: 300)))
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 300, y: 800)))
        type("remember", in: model)
        let image = try #require(await model.thumbnail(of: 0, pixels: 1000))
        let red = try colour(in: image, at: CGPoint(x: 300, y: 300)), black = try colour(in: image, at: CGPoint(x: 700, y: 300))
        let yellow = try colour(in: image, at: CGPoint(x: 300, y: 900))
        #expect(red[0] > 200 && red[1] < 100)
        #expect(black.allSatisfy { $0 < 40 })
        #expect(yellow[0] > 220 && yellow[2] < 200)
        let pdf = try #require(PDFDocument(url: try await model.export()))
        #expect(pdf.page(at: 0)?.string?.contains("remember") == true)
    }

    @Test func somethingElseIsNoPicture() throws {
        let model = try notebook()
        #expect(throws: SubjectFileError.self) {
            try model.addPicture(Data("no".utf8), name: "x", at: model.middleSpot)
        }
        #expect(model.index.items.isEmpty)
    }

    @Test func aLargePictureIsMadeSmaller() throws {
        let made = try #require(ItemPicture.made(from: picture(.systemBlue, width: 4000, height: 1000)))
        #expect(UIImage(data: made.data)?.size == CGSize(width: 2400, height: 600))
        #expect(made.size == CGSize(width: 1200, height: 300))
    }

    @Test func onlyOldFilesThatNobodyNeedsGo() throws {
        let model = try notebook()
        try model.addPicture(picture(.red), name: "a", at: model.middleSpot)
        try model.addPicture(picture(.systemBlue), name: "b", at: model.middleSpot)
        let kept = try #require(model.index.items[0].file), gone = try #require(model.index.items[1].file)
        model.delete(model.index.items[1])
        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: model.folder.url.appending(path: name).path) }
        model.folder.dropUnusedItemFiles(of: model.index)
        #expect(exists(kept) && exists(gone))
        let later = Date.now.addingTimeInterval(Double(DeletedPage.days + 1) * 86_400)
        // A list that was damaged once may have lost some of them.
        let damaged = model.folder.url.appending(path: "index.json.damaged-1")
        try Data().write(to: damaged)
        model.folder.dropUnusedItemFiles(of: model.index, now: later)
        #expect(exists(gone))
        try FileManager.default.removeItem(at: damaged)
        model.folder.dropUnusedItemFiles(of: model.index, now: later)
        #expect(exists(kept) && !exists(gone))
    }

    // MARK: Slides of pieces

    @Test func aPieceLeadsBackToItsPage() throws {
        let store = FolderStore(files: place.files, recent: RecentFiles(defaults: try #require(UserDefaults(suiteName: "ItemTests.\(UUID())"))))
        store.load()
        let one = try place.files.createNotebook("One", in: place.subject), two = try place.files.createNotebook("Two", in: place.subject)
        let from = try store.open(one, of: place.subject), to = try store.open(two, of: place.subject)
        from.addPage(after: 0)
        let source = from.source(of: Piece(page: 1, rect: CGRect(x: 100, y: 100, width: 200, height: 100)))
        // The page moves, and the piece still finds it.
        from.movePages([1], before: 0)
        from.save()
        let opened = try #require(try to.openSource?(source, [to]))
        #expect(opened.file.id == one.id && opened.target?.page == 0)
        // A document that is open already is never opened twice.
        opened.origin = to
        let back = PageItem.Source(subject: place.subject.id, file: two.id, name: "Two", page: 0, rect: .zero)
        #expect(try opened.openSource?(back, opened.openDocuments) === to)
        var missing = source
        missing.file = "Notebooks/Gone.amginotebook"
        missing.name = "Gone"
        #expect(throws: SubjectFileError.self) { try to.openSource?(missing, [to]) }
    }

    // MARK: Screen

    @Test func theScreenShowsWhatIsChosen() throws {
        let model = try notebook()
        model.addWords("one", at: PageSpot(page: 0, point: CGPoint(x: 300, y: 300)))
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 300, y: 700)))
        type("two", in: model)
        let view = screen(of: model)
        let page = try #require(view.pages[0])
        func shown<T: UIView>(_: T.Type) -> [T] { page.subviews.compactMap { $0 as? T } }
        #expect(shown(PageItemView.self).count == 2)
        #expect(shown(ItemFrameView.self).isEmpty)
        // The ink is above everything that lies on the page.
        let ink = try #require(page.subviews.firstIndex(of: page.canvas))
        #expect(page.subviews.prefix(ink).filter { $0 is PageItemView }.count == 2)

        model.chosenItem = model.index.items[0].id
        view.show(content(of: model))
        #expect(shown(ItemFrameView.self).count == 1)

        // From one box straight into the next: each has its own words.
        model.type(in: model.index.items[0])
        view.show(content(of: model))
        #expect(shown(ItemTextView.self).map(\.value.plain) == ["one"])
        model.type(in: model.index.items[1])
        view.show(content(of: model))
        #expect(shown(ItemTextView.self).map(\.value.plain) == ["two"])
        #expect(model.index.items.compactMap(\.text?.plain) == ["one", "two"])
        model.setMode(.read)
        view.show(content(of: model))
        #expect(shown(ItemTextView.self).isEmpty && shown(ItemFrameView.self).isEmpty)
    }

    @Test func aCardComesFromWords() {
        let withHeading = CardMakerModel(deckID: nil, words: TypedText(lines: [
            .init(style: .heading, parts: [.init(text: "Why a baseline?")]), .init(style: .bullet, parts: [.init(text: "less variance")]),
        ]))
        #expect(withHeading.questionText == "Why a baseline?")
        #expect(withHeading.answerText.contains("less variance"))
        #expect(!withHeading.hasPicture && withHeading.hasAnswer)
        let plain = CardMakerModel(deckID: nil, words: TypedText(plain: "less variance"))
        #expect(plain.questionText.isEmpty && plain.answerText == "less variance")
    }
}
