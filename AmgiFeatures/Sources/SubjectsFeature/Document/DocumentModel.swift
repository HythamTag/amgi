//
//  DocumentModel.swift
//  SubjectsFeature
//

import AnkiKit
import Foundation
import Observation
import PDFKit
import PencilKit
import Theme
import UIKit

/// A place to scroll to. A new `id` asks again for the same place.
struct PageTarget: Equatable {
    var id: Int
    var page: Int
    var rect: CGRect?
}

struct SearchHit: Identifiable, Equatable {
    let id: Int
    let page: Int
    let rect: CGRect?
    let text: String
}

/// An open document or notebook: its pages, everything written on them and the
/// derivations. A PDF is only ever read.
@Observable @MainActor
final class DocumentModel: Identifiable {
    let file: SubjectFile
    let folder: WritingFolder
    let tools: WritingTools
    @ObservationIgnored let renderer = PageRenderer()

    private(set) var layout: PaperLayout
    private(set) var index: WritingIndex
    private(set) var openDerivation: Derivation?
    private(set) var target: PageTarget?
    private(set) var currentPage = 0
    /// Derivations with something on their paper, as far as they were opened.
    private(set) var writtenDerivations: Set<UUID> = []
    /// The next stroke is a loop around a piece of a slide.
    var isLooping = false
    /// What was looped last, until its menu is closed.
    var piece: Piece?
    private(set) var mode = DocumentMode.write
    /// Covers that were lifted in this test.
    private(set) var liftedCovers: Set<UUID> = []
    var saveError: String?
    /// Where new cards go first.
    let deckID: DeckID?

    /// `nil` for a notebook.
    @ObservationIgnored private let document: PDFDocument?
    @ObservationIgnored private let slides: [CGSize]
    @ObservationIgnored private var ink: [InkKey: PKDrawing] = [:]
    @ObservationIgnored private var unsaved: Set<InkKey> = []
    @ObservationIgnored private var isIndexUnsaved = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(file: SubjectFile, folder: WritingFolder, tools: WritingTools = WritingTools(), deckID: DeckID? = nil) {
        self.file = file
        self.deckID = deckID
        self.folder = folder
        self.tools = tools
        let document = file.isNotebook ? nil : PDFDocument(url: file.url)
        self.document = document
        var index = file.isNotebook ? folder.loadNotebook() : folder.loadIndex()
        folder.dropOldPages(of: &index)
        self.index = index
        slides = (0..<(document?.pageCount ?? 0)).map { number in
            PaperLayout.slide(for: document?.page(at: number)?.shownSize ?? .zero)
        }
        layout = Self.layout(of: index, slides: slides)
        if layout.pages.indices.contains(index.lastPage) {
            currentPage = index.lastPage
            target = PageTarget(id: 0, page: index.lastPage)
        }
    }

    private static func layout(of index: WritingIndex, slides: [CGSize]) -> PaperLayout {
        PaperLayout(slides: index.notebook?.pages.map(\.size) ?? slides, space: index.space)
    }

    var pageCount: Int { layout.pages.count }
    var isNotebook: Bool { index.notebook != nil }
    /// The text of a PDF. Handwriting has none.
    var canSearch: Bool { document != nil }

    func key(of page: Int) -> InkKey { index.key(of: page) }

    func look(of page: Int) -> PageLook {
        index.look(of: page, size: layout.slides[page], document: file.url, folder: folder.url)
    }

    // MARK: Ink

    func drawing(for key: InkKey) -> PKDrawing {
        if let drawing = ink[key] { return drawing }
        var drawing = PKDrawing()
        if let data = folder.ink(key) {
            do {
                drawing = try PKDrawing(data: data)
            } catch {
                folder.setAside(key)
            }
        }
        ink[key] = drawing
        return drawing
    }

    func record(_ drawing: PKDrawing, for key: InkKey) {
        ink[key] = drawing
        unsaved.insert(key)
        noteWhetherWritten(key)
        saveSoon()
    }

    private func noteWhetherWritten(_ key: InkKey) {
        guard case .derivation(let id) = key else { return }
        let isWritten = !drawing(for: key).strokes.isEmpty
        guard isWritten != writtenDerivations.contains(id) else { return }
        if isWritten { writtenDerivations.insert(id) } else { writtenDerivations.remove(id) }
    }

    /// About a second after a stroke, between two strokes.
    private func saveSoon() {
        guard saving == nil else { return }
        saving = Task { [weak self] in
            repeat { try? await Task.sleep(for: .seconds(1)) } while !Task.isCancelled && self?.tools.isWriting == true
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Writes everything that is not on disk yet. What fails stays unsaved and
    /// is tried again with the next stroke.
    func save() {
        saving?.cancel()
        saving = nil
        do {
            for key in unsaved {
                let drawing = drawing(for: key)
                try folder.save(drawing.strokes.isEmpty ? nil : drawing.dataRepresentation(), for: key)
                unsaved.remove(key)
            }
            if isIndexUnsaved {
                try folder.save(index)
                isIndexUnsaved = false
            }
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func changeIndex(_ change: (inout WritingIndex) -> Void) {
        change(&index)
        isIndexUnsaved = true
        saveSoon()
    }

    /// For changes to the pages themselves: their number, order, size or paper.
    func changePages(_ change: (inout WritingIndex) -> Void) {
        changeIndex(change)
        layout = Self.layout(of: index, slides: slides)
        liftedCovers.formIntersection(index.covers.map(\.id))
        if let open = openDerivation {
            openDerivation = index.derivations.first { $0.id == open.id }
            updateTools()
        }
        // What was looped may be on another page now.
        piece = nil
        currentPage = min(max(index.lastPage, 0), max(pageCount - 1, 0))
    }

    /// Deletes pages for good. They are in the list of the deleted ones.
    func dropDeletedPages(_ ids: Set<UUID>) {
        save()
        for id in ids {
            ink[.sheet(id)] = nil
            unsaved.remove(.sheet(id))
        }
        folder.dropPages(ids, of: &index)
    }

    // MARK: Pages

    func pageBecameCurrent(_ page: Int) {
        guard page != currentPage else { return }
        currentPage = page
        changeIndex { $0.lastPage = page }
    }

    func show(page: Int, rect: CGRect? = nil) {
        target = PageTarget(id: (target?.id ?? 0) + 1, page: page, rect: rect)
    }

    // MARK: Read, write, test

    func setMode(_ new: DocumentMode) {
        guard new != mode else { return }
        mode = new
        isLooping = false
        // Every test starts with everything hidden.
        liftedCovers = []
        updateTools()
    }

    private func updateTools() {
        tools.setInUse(mode == .write || openDerivation != nil)
    }

    // MARK: Pieces

    func looped(page: Int, rect: CGRect) {
        isLooping = false
        piece = Piece(page: page, rect: rect)
    }

    func writeBeside(_ piece: Piece) {
        self.piece = nil
        addDerivation(page: piece.page, rect: piece.rect)
    }

    /// A piece of a page as it looks now, with the ink on it.
    func picture(page: Int, rect: CGRect) async -> UIImage? {
        guard layout.slides.indices.contains(page) else { return nil }
        let area = rect.insetBy(dx: -8, dy: -8).intersection(CGRect(origin: .zero, size: layout.slides[page]))
        guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
        return await renderer.image(of: look(of: page), region: area, pixels: min(area.width * 2, 2000), ink: inkData(of: page))
    }

    func thumbnail(of page: Int, pixels: CGFloat) async -> UIImage? {
        guard layout.slides.indices.contains(page) else { return nil }
        return await thumbnail(look(of: page), ink: inkData(of: page), pixels: pixels)
    }

    /// Of a page that is not in the notebook now.
    func thumbnail(of page: NotebookPage, pixels: CGFloat) async -> UIImage? {
        await thumbnail(page.look(in: folder.url), ink: data(for: .sheet(page.id)), pixels: pixels)
    }

    /// `pixels` wide, with the ink. Of a long page the beginning.
    private func thumbnail(_ look: PageLook, ink: Data?, pixels: CGFloat) async -> UIImage? {
        let region = CGRect(x: 0, y: 0, width: look.size.width, height: min(look.size.height, NotebookPage.sheetHeight))
        return await renderer.image(of: look, region: region, pixels: pixels, ink: ink)
    }

    func inkData(of page: Int) -> Data? { data(for: key(of: page)) }

    /// `nil` when nothing is written.
    func data(for key: InkKey) -> Data? {
        let drawing = drawing(for: key)
        return drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
    }

    // MARK: Covers

    func cover(_ piece: Piece) {
        self.piece = nil
        changeIndex { $0.covers.append(Cover(id: UUID(), page: piece.page, rect: piece.rect)) }
    }

    func toggle(_ cover: Cover) {
        if liftedCovers.remove(cover.id) == nil { liftedCovers.insert(cover.id) }
    }

    func hideAllAgain() { liftedCovers = [] }

    func delete(_ cover: Cover) {
        liftedCovers.remove(cover.id)
        changeIndex { $0.covers.removeAll { $0.id == cover.id } }
    }

    // MARK: Extra paper

    private static let spaceStep: CGFloat = 400

    /// A page of paper becomes longer itself, a printed one gets paper below it.
    private func isPaper(_ page: Int) -> Bool {
        if case .paper = look(of: page).base { true } else { false }
    }

    func addSpace(below page: Int) {
        guard layout.pages.indices.contains(page) else { return }
        let isPaper = isPaper(page)
        changePages {
            if isPaper {
                $0.notebook?.pages[page].height += Self.spaceStep
            } else {
                $0.space[page, default: 0] += Self.spaceStep
            }
        }
    }

    /// Where the page would end without its empty extra paper.
    private func shortest(_ page: Int) -> CGFloat {
        let drawing = drawing(for: key(of: page))
        let end = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY
        return isPaper(page) ? max(NotebookPage.sheetHeight, (end + 60).rounded(.up)) : layout.slides[page].height
    }

    /// Only empty paper can go.
    func canRemoveSpace(below page: Int) -> Bool {
        guard layout.pages.indices.contains(page) else { return false }
        if isPaper(page) { return layout.pages[page].height > shortest(page) + 1 }
        guard index.space[page] != nil else { return false }
        let drawing = drawing(for: key(of: page))
        return drawing.strokes.isEmpty || drawing.bounds.maxY <= layout.slides[page].height
    }

    func removeSpace(below page: Int) {
        guard canRemoveSpace(below: page) else { return }
        let height = shortest(page), isPaper = isPaper(page)
        changePages {
            if isPaper {
                $0.notebook?.pages[page].height = height
            } else {
                $0.space[page] = nil
            }
        }
    }

    /// A page that is longer than a sheet, or has paper below it, grows before
    /// the writing reaches its end. A notebook gets its next page instead.
    func writingEnded(on page: Int) {
        guard layout.pages.indices.contains(page) else { return }
        let drawing = drawing(for: key(of: page)), height = layout.pages[page].height
        guard !drawing.strokes.isEmpty else { return }
        let isLong = isPaper(page) ? height > NotebookPage.sheetHeight : index.space[page] != nil
        if isLong {
            if drawing.bounds.maxY > height - 140 { addSpace(below: page) }
        } else if let notebook = index.notebook, notebook.growsByItself, page == notebook.pages.count - 1,
                  drawing.bounds.maxY > height * 0.6 {
            let next = NotebookPage(paper: notebook.paper)
            changePages { $0.insert([next], at: page + 1) }
        }
    }

    // MARK: Derivations

    func addDerivation(page: Int, rect: CGRect) {
        isLooping = false
        let derivation = Derivation(id: UUID(), title: "", page: page, rect: rect, created: .now)
        changeIndex { $0.derivations.append(derivation) }
        open(derivation)
    }

    func open(_ derivation: Derivation) {
        isLooping = false
        openDerivation = derivation
        updateTools()
        noteWhetherWritten(.derivation(derivation.id))
        show(page: derivation.page, rect: derivation.rect)
    }

    func closeDerivation() {
        openDerivation = nil
        updateTools()
        save()
    }

    func rename(_ derivation: Derivation, to title: String) {
        guard let place = index.derivations.firstIndex(where: { $0.id == derivation.id }) else { return }
        changeIndex { $0.derivations[place].title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if openDerivation?.id == derivation.id { openDerivation = index.derivations[place] }
    }

    func delete(_ derivation: Derivation) {
        if openDerivation?.id == derivation.id {
            openDerivation = nil
            updateTools()
        }
        changeIndex { $0.derivations.removeAll { $0.id == derivation.id } }
        record(PKDrawing(), for: .derivation(derivation.id))
        save()
    }

    func title(of derivation: Derivation) -> String {
        derivation.title.isEmpty ? L("Derivation") : derivation.title
    }

    // MARK: Search

    func find(_ text: String) -> [SearchHit] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 1, let document else { return [] }
        return document.findString(text, withOptions: [.caseInsensitive, .diacriticInsensitive])
            .prefix(200)
            .enumerated()
            .compactMap { number, selection -> SearchHit? in
                guard let page = selection.pages.first else { return nil }
                let rect = page.paperRect(selection.bounds(for: page))
                let line = selection.copy() as? PDFSelection
                line?.extendForLineBoundaries()
                let shown = (line?.string ?? selection.string ?? text).replacingOccurrences(of: "\n", with: " ")
                return SearchHit(id: number, page: document.index(for: page), rect: rect, text: shown)
            }
    }
}
