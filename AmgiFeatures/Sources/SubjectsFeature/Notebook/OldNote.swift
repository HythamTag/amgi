//
//  OldNote.swift
//  SubjectsFeature
//

import Foundation
import PencilKit

/// A note of an older version: one file with the ink of one page without an
/// end. An empty file is an empty note.
struct OldNote {
    static let fileExtension = "amginote"
    /// Where that version kept the paper of all notes.
    static let patternKey = "subjects.notePattern"
    /// Its lines were 36 apart on a page that is 1000 wide.
    private static let distance = 36 / Double(PaperPrint.millimetre)

    let ink: Data
    let height: CGFloat
    let paper: Paper

    init(data: Data, pattern: String? = UserDefaults.standard.string(forKey: patternKey)) throws {
        ink = data
        let end = data.isEmpty ? 0 : try PKDrawing(data: data).bounds.maxY
        // A page that is longer than a sheet grows on, as the note did.
        height = end.isFinite && end > NotebookPage.sheetHeight - 100 ? (end + 400).rounded(.up) : NotebookPage.sheetHeight
        var paper = Paper()
        paper.pattern = switch pattern {
        case "plain": .empty
        case "grid": .squares
        default: .lines
        }
        paper.distance = Self.distance
        self.paper = paper
    }

    /// The ink is copied as it is, so not one stroke changes.
    func write(to folder: WritingFolder) throws {
        let page = NotebookPage(paper: paper, height: height)
        if !ink.isEmpty { try folder.save(ink, for: .sheet(page.id)) }
        try folder.save(WritingIndex(notebook: Notebook(pages: [page], paper: paper)))
    }
}
