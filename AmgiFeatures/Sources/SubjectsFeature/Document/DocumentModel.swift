//
//  DocumentModel.swift
//  SubjectsFeature
//

import Foundation
import Observation
import PDFKit
import PencilKit
import Theme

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

/// An open document: its pages, everything written on them and the
/// derivations. The PDF is only ever read.
@Observable @MainActor
final class DocumentModel: Identifiable {
    let file: SubjectFile
    let folder: WritingFolder
    let tools: WritingTools
    @ObservationIgnored let renderer: PageRenderer

    private(set) var layout: PaperLayout
    private(set) var index: WritingIndex
    private(set) var openDerivation: Derivation?
    private(set) var target: PageTarget?
    private(set) var currentPage = 0
    /// Derivations with something on their paper, as far as they were opened.
    private(set) var writtenDerivations: Set<UUID> = []
    var isPickingFormula = false
    var saveError: String?

    @ObservationIgnored private let document: PDFDocument?
    @ObservationIgnored private var ink: [InkKey: PKDrawing] = [:]
    @ObservationIgnored private var unsaved: Set<InkKey> = []
    @ObservationIgnored private var isIndexUnsaved = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(file: SubjectFile, folder: WritingFolder, tools: WritingTools = WritingTools()) {
        self.file = file
        self.folder = folder
        self.tools = tools
        renderer = PageRenderer(url: file.url)
        let document = PDFDocument(url: file.url)
        self.document = document
        let index = folder.loadIndex()
        self.index = index
        let slides = (0..<(document?.pageCount ?? 0)).map { number in
            PaperLayout.slide(for: document?.page(at: number)?.shownSize ?? .zero)
        }
        layout = PaperLayout(slides: slides, space: index.space)
        if slides.indices.contains(index.lastPage) {
            currentPage = index.lastPage
            target = PageTarget(id: 0, page: index.lastPage)
        }
    }

    var pageCount: Int { layout.pages.count }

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

    // MARK: Pages

    func pageBecameCurrent(_ page: Int) {
        guard page != currentPage else { return }
        currentPage = page
        changeIndex { $0.lastPage = page }
    }

    func show(page: Int, rect: CGRect? = nil) {
        target = PageTarget(id: (target?.id ?? 0) + 1, page: page, rect: rect)
    }

    // MARK: Extra paper

    private static let spaceStep: CGFloat = 400

    func addSpace(below page: Int) {
        guard layout.pages.indices.contains(page) else { return }
        changeIndex { $0.space[page, default: 0] += Self.spaceStep }
        layout = PaperLayout(slides: layout.slides, space: index.space)
    }

    /// Only empty paper can go.
    func canRemoveSpace(below page: Int) -> Bool {
        guard index.space[page] != nil, layout.slides.indices.contains(page) else { return false }
        let drawing = drawing(for: .page(page))
        return drawing.strokes.isEmpty || drawing.bounds.maxY <= layout.slides[page].height
    }

    func removeSpace(below page: Int) {
        guard canRemoveSpace(below: page) else { return }
        changeIndex { $0.space[page] = nil }
        layout = PaperLayout(slides: layout.slides, space: index.space)
    }

    /// Extra paper grows before the writing reaches its end.
    func writingEnded(on page: Int) {
        guard index.space[page] != nil, layout.pages.indices.contains(page) else { return }
        let drawing = drawing(for: .page(page))
        guard !drawing.strokes.isEmpty, drawing.bounds.maxY > layout.pages[page].height - 140 else { return }
        addSpace(below: page)
    }

    // MARK: Derivations

    func addDerivation(page: Int, rect: CGRect) {
        isPickingFormula = false
        let derivation = Derivation(id: UUID(), title: "", page: page, rect: rect, created: .now)
        changeIndex { $0.derivations.append(derivation) }
        open(derivation)
    }

    func open(_ derivation: Derivation) {
        isPickingFormula = false
        openDerivation = derivation
        noteWhetherWritten(.derivation(derivation.id))
        show(page: derivation.page, rect: derivation.rect)
    }

    func closeDerivation() {
        openDerivation = nil
        save()
    }

    func rename(_ derivation: Derivation, to title: String) {
        guard let place = index.derivations.firstIndex(where: { $0.id == derivation.id }) else { return }
        changeIndex { $0.derivations[place].title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if openDerivation?.id == derivation.id { openDerivation = index.derivations[place] }
    }

    func delete(_ derivation: Derivation) {
        if openDerivation?.id == derivation.id { openDerivation = nil }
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
