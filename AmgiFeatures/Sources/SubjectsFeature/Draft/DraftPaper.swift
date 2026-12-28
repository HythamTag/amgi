//
//  DraftPaper.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import Observation
import PencilKit
import Theme

/// Paper to try something out, in front of the pages. Every document has one
/// sheet, and what is on it stays until someone takes a new one.
@Observable @MainActor
final class DraftPaper {
    /// As wide as the panel, so the pen is as thick as on the page behind it.
    static let paperWidth: CGFloat = 420

    private(set) var ink: PKDrawing
    /// One more for every ink that did not come from the pen.
    private(set) var sheet = 0

    @ObservationIgnored private let folder: WritingFolder
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(folder: WritingFolder) {
        self.folder = folder
        ink = folder.loadDraft().flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
    }

    var isEmpty: Bool { ink.strokes.isEmpty }

    func write(_ new: PKDrawing) {
        ink = new
        guard saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { self?.save() }
        }
    }

    /// Shows other ink, such as none.
    func replace(with new: PKDrawing) {
        ink = new
        sheet += 1
        save()
    }

    func save() {
        saving?.cancel()
        saving = nil
        try? folder.saveDraft(isEmpty ? nil : ink.dataRepresentation())
    }
}

extension WritingFolder {
    /// It is no page, so older versions know nothing of it.
    private var draftURL: URL { url.appending(path: "draft.drawing") }

    func loadDraft() -> Data? { try? Data(contentsOf: draftURL) }

    func saveDraft(_ ink: Data?) throws {
        if let ink {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try ink.write(to: draftURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: draftURL.path) {
            try FileManager.default.removeItem(at: draftURL)
        }
    }
}

extension DocumentModel {
    /// Another sheet of paper is in front of the pages.
    var paperIsOnTop: Bool { draft != nil || large != nil || asked != nil }

    func toggleDraft() {
        if let open = draft {
            open.save()
            draft = nil
        } else {
            large = nil
            draft = DraftPaper(folder: folder)
        }
        pauseTools(false)
    }

    /// In a notebook the draft becomes its next page, elsewhere a notebook of
    /// the folder.
    /// - Returns: its name, or `nil` for a page of this notebook.
    func keep(_ draft: DraftPaper) throws -> String? {
        let ink = draft.ink, end = (ink.bounds.maxY + 60).rounded(.up)
        if let notebook = index.notebook, !isBoard {
            let page = NotebookPage(paper: notebook.paper, height: max(NotebookPage.sheetHeight, end))
            addPages([page], after: currentPage)
            record(ink, for: .sheet(page.id))
            showInk?(.sheet(page.id), ink)
            save()
            return nil
        }
        guard let maps else { return nil }
        let file = try maps.files.createNotebook(L("\(self.file.name), draft"), in: maps.subject)
        let folder = maps.files.writing(on: file, of: maps.subject)
        var index = folder.loadNotebook()
        guard let page = index.notebook?.pages.first else { return file.name }
        try folder.save(ink.dataRepresentation(), for: .sheet(page.id))
        if end > NotebookPage.sheetHeight {
            index.notebook?.pages[0].height = end
            try folder.save(index)
        }
        return file.name
    }

    /// Only where a draft has somewhere to go.
    var canKeepDraft: Bool { maps != nil || (isNotebook && !isBoard) }
}
