//
//  DocumentHighlights.swift
//  SubjectsFeature
//

import Foundation
import PDFKit

extension DocumentModel {
    /// A page of a notebook has pens for that.
    var canHighlight: Bool { document != nil }

    /// The words from one point to another, always whole ones. `nil` where
    /// nothing is printed.
    func words(from start: CGPoint, to end: CGPoint, on page: Int) -> Piece? {
        guard let paper = document?.printedPage(at: page), let first = paper.word(at: start) else { return nil }
        let last = paper.word(at: end) ?? first, low = min(first.location, last.location)
        guard let selection = paper.selection(for: NSRange(location: low, length: max(NSMaxRange(first), NSMaxRange(last)) - low)) else { return nil }
        return piece(of: selection, on: page)
    }

    /// The printed words in a loop. A loop around a drawing has none.
    func printedWords(in piece: Piece) -> Piece? {
        guard piece.text.isEmpty else { return piece }
        guard let paper = document?.printedPage(at: piece.page), let rect = paper.pdfRect(piece.rect), let selection = paper.selection(for: rect) else { return nil }
        return self.piece(of: selection, on: piece.page)
    }

    /// The part of a slide in a loop. The paper beside and below it has
    /// nothing printed on it, and an own page neither.
    func printed(in area: CGRect, on page: Int, hasWriting: Bool = false) -> Piece? {
        guard document != nil, index.sheet(of: page) == nil, layout.slides.indices.contains(page) else { return nil }
        let slide = CGRect(origin: .zero, size: layout.slides[page]), rect = area.intersection(slide)
        guard !rect.isNull, rect.width >= 8, rect.height >= 8 else { return nil }
        return Piece(page: page, rect: wholeWords(in: rect, on: page, hasWriting: hasWriting).intersection(slide))
    }

    func wholeWords(in area: CGRect, on page: Int, hasWriting: Bool) -> CGRect {
        guard index.sheet(of: page) == nil, let paper = document?.printedPage(at: page) else { return area }
        return WholeWords(paper).area(for: area, trims: !hasWriting)
    }

    private func piece(of selection: PDFSelection, on page: Int) -> Piece? {
        guard let paper = document?.printedPage(at: page) else { return nil }
        let lines = selection.selectionsByLine().compactMap { paper.paperRect($0.bounds(for: paper)) }.filter { $0.width > 1 && $0.height > 1 }
        let text = (selection.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !lines.isEmpty, !text.isEmpty else { return nil }
        return Piece(page: page, rect: lines.reduce(CGRect.null) { $0.union($1) }, text: text, lines: lines)
    }

    // MARK: Colours

    /// Another colour when it has one already.
    func highlight(_ piece: Piece, _ tint: HighlightTint) {
        if let id = piece.highlight {
            return changeIndex { index in
                guard let place = index.highlights.firstIndex(where: { $0.id == id }) else { return }
                index.highlights[place].tint = tint
            }
        }
        let words = printedWords(in: piece)
        let new = Highlight(
            id: UUID(), page: piece.page, rects: words?.lines ?? [piece.rect], tint: tint, text: words?.text ?? "", created: .now
        )
        // The same words again only change their colour.
        changeIndex { index in
            index.highlights.removeAll { $0.page == new.page && $0.rects == new.rects }
            index.highlights.append(new)
        }
    }

    func tint(of piece: Piece) -> HighlightTint? { index.highlights.first { $0.id == piece.highlight }?.tint }

    func removeHighlight(_ id: UUID) { changeIndex { $0.highlights.removeAll { $0.id == id } } }

    func highlight(at point: CGPoint, on page: Int) -> Highlight? {
        index.highlights.last { one in one.page == page && one.rects.contains { $0.insetBy(dx: -4, dy: -4).contains(point) } }
    }

    func piece(of highlight: Highlight) -> Piece {
        Piece(page: highlight.page, rect: highlight.rect, text: highlight.text, lines: highlight.rects, highlight: highlight.id)
    }
}

private extension PDFPage {
    /// `point` on paper.
    func word(at point: CGPoint) -> NSRange? {
        guard let spot = pdfRect(CGRect(origin: point, size: CGSize(width: 1, height: 1))) else { return nil }
        // It takes the nearest word, however far that is.
        guard let word = selectionForWord(at: CGPoint(x: spot.midX, y: spot.midY)), let rect = paperRect(word.bounds(for: self)),
              rect.insetBy(dx: -14, dy: -12).contains(point), word.numberOfTextRanges(on: self) > 0 else { return nil }
        let range = word.range(at: 0, on: self)
        return range.location == NSNotFound || range.length == 0 ? nil : range
    }
}
