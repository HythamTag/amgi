//
//  QuickNoteModel.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import Observation
import PencilKit
import Theme

/// Something to write down before it is gone. It becomes a notebook with one
/// page at the first line, so nothing is lost when the app closes. A board or a
/// map opens as it always does.
@Observable @MainActor
final class QuickNoteModel: Identifiable {
    /// The page starts to grow so far below the last line.
    private static let margin: CGFloat = 60

    private(set) var document: DocumentModel?
    /// `nil` stays among the notes that are not sorted.
    var folder: Subject.ID?
    /// The one of the last quick note, until someone chooses another.
    private(set) var paper: Paper
    var error: String?

    @ObservationIgnored let tools: WritingTools
    @ObservationIgnored private let store: FolderStore
    @ObservationIgnored private let now: Date
    @ObservationIgnored private let defaults: UserDefaults
    private static let paperKey = "subjects.quickPaper"

    init(store: FolderStore, tools: WritingTools = WritingTools(), now: Date = .now, defaults: UserDefaults = .standard) {
        self.store = store
        self.tools = tools
        self.now = now
        self.defaults = defaults
        paper = defaults.data(forKey: Self.paperKey).flatMap { try? JSONDecoder().decode(Paper.self, from: $0) } ?? Paper()
    }

    /// Also below what is written already.
    func choose(_ pattern: PaperPattern) {
        paper.choose(pattern)
        defaults.set(try? JSONEncoder().encode(paper), forKey: Self.paperKey)
        document?.changeNotebook { [paper] in
            $0.paper = paper
            for place in $0.pages.indices { $0.pages[place].paper = paper }
        }
    }

    /// A board or a map instead of the page, where the note would have gone.
    func open(_ kind: NotebookKind) -> DocumentModel? {
        // A page that is empty again leaves nothing behind.
        guard kind != .pages, isEmpty, finish() else { return nil }
        document = nil
        do {
            let files = store.files, subject = store.subjects.first { $0.id == folder } ?? files.unsorted
            let file = try kind == .map ? files.createMap("", in: subject) : files.createNotebook("", .board(), in: subject)
            store.load()
            return try store.open(file, of: subject)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    private(set) var isEmpty = true
    var ink: PKDrawing { document.map { $0.drawing(for: $0.key(of: 0)) } ?? PKDrawing() }

    func write(_ drawing: PKDrawing) {
        do {
            if document == nil {
                guard !drawing.strokes.isEmpty else { return }
                let files = store.files
                let file = try files.createNotebook(Self.name(now), .new(paper: paper), in: files.unsorted)
                document = DocumentModel(file: file, folder: files.writing(on: file, of: files.unsorted), tools: tools, subject: files.unsorted.id)
            }
            guard let document else { return }
            document.record(drawing, for: document.key(of: 0))
            isEmpty = drawing.strokes.isEmpty
        } catch {
            self.error = error.localizedDescription
        }
    }

    func save() { document?.save() }

    /// Puts it where it belongs. Without a line there is nothing to keep.
    /// - Returns: whether all of it worked.
    func finish() -> Bool {
        guard let document else { return true }
        let files = store.files
        do {
            if isEmpty {
                document.save()
                try files.delete(document.file, of: files.unsorted)
            } else {
                let end = ink.bounds.maxY + Self.margin
                if end > NotebookPage.sheetHeight { document.changeNotebook { $0.pages[0].height = end } }
                document.save()
                if let error = document.saveError {
                    self.error = error
                    return false
                }
                if let folder, let subject = store.subjects.first(where: { $0.id == folder }) {
                    _ = try store.move(document.file, from: files.unsorted, to: subject)
                }
            }
            store.load()
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// The name says when; what it is about, people can say later.
    static func name(_ date: Date) -> String {
        L("Note, \(date.formatted(.dateTime.day().month(.wide).hour().minute()))")
    }
}
