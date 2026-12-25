//
//  LectureReader.swift
//  SubjectsFeature
//

import Foundation
import PDFKit

/// Finds out what the slides of a PDF are about.
actor LectureReader {
    static let shared = LectureReader()

    func outline(of url: URL) -> LectureOutline? {
        guard let document = PDFDocument.readable(url), document.pageCount > 0 else { return nil }
        let contents = Self.contents(of: document)
        let first = document.page(at: 0)?.shownSize ?? .zero
        // A page that stands is a script, and has more on it than one topic.
        if first.height > first.width { return LectureOutline(chapters: contents) }
        let named = Set(contents.map(\.page))
        // With a name for nearly every slide there is no need to look at them.
        let looks = named.count * 5 < document.pageCount * 4
        var titles: [String?] = []
        for number in 0..<document.pageCount {
            if Task.isCancelled { return nil }
            titles.append(looks || !named.contains(number) ? autoreleasepool { document.page(at: number).flatMap(Self.title) } : nil)
        }
        return LectureOutline(titles: titles, contents: contents)
    }

    private static func title(of page: PDFPage) -> String? {
        let size = page.shownSize
        let lines = page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine() ?? []
        guard size.width > 0 else { return nil }
        return LectureOutline.title(of: lines.compactMap { line in
            page.paperRect(line.bounds(for: page)).map { LectureOutline.Line(text: line.string ?? "", rect: $0) }
        }, in: CGSize(width: PaperLayout.pageWidth, height: PaperLayout.pageWidth * size.height / size.width))
    }

    private static func contents(of document: PDFDocument) -> [LectureOutline.Entry] {
        var entries: [LectureOutline.Entry] = []
        func read(_ outline: PDFOutline, _ level: Int) {
            for number in 0..<outline.numberOfChildren {
                guard let child = outline.child(at: number) else { continue }
                if let page = child.destination?.page {
                    entries.append(.init(title: child.label ?? "", page: document.index(for: page), level: level))
                }
                // Deeper than this no map needs them.
                if level < 3 { read(child, level + 1) }
            }
        }
        if let root = document.outlineRoot { read(root, 0) }
        return entries.filter { (0..<document.pageCount).contains($0.page) }
    }
}
