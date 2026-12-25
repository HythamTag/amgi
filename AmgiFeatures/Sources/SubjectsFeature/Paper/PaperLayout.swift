//
//  PaperLayout.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the pages of a document lie, one below the other.
///
/// Every page is 1000 wide, whatever its size in the PDF. A pen is therefore
/// equally thick on a slide and on a sheet of A4.
struct PaperLayout: Equatable, Sendable {
    static let pageWidth: CGFloat = 1000
    static let gap: CGFloat = 16
    /// What a screen shows from edge to edge without a zoom.
    static let screenWidth = pageWidth + 2 * gap

    /// The printed part of each page.
    let slides: [CGSize]
    /// Each page with its extra paper.
    let pages: [CGRect]
    let size: CGSize
    /// Only one page, and it goes to the edges of the screen.
    let isBoard: Bool

    init(board: CGSize) {
        slides = [board]
        pages = [CGRect(origin: .zero, size: board)]
        size = board
        isBoard = true
    }

    init(slides: [CGSize], space: [Int: CGFloat] = [:]) {
        self.slides = slides
        var top = Self.gap
        pages = slides.enumerated().map { index, slide in
            let page = CGRect(x: Self.gap, y: top, width: slide.width, height: slide.height + (space[index] ?? 0))
            top = page.maxY + Self.gap
            return page
        }
        size = CGSize(width: Self.screenWidth, height: top)
        isBoard = false
    }

    /// Size on paper of a page with this size in the PDF.
    static func slide(for size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: pageWidth, height: pageWidth) }
        return CGSize(width: pageWidth, height: pageWidth * size.height / size.width)
    }

    /// Pages that a stretch from `top` to `bottom` touches.
    func pages(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
        let first = pages.firstIndex { $0.maxY >= top } ?? pages.count
        let end = pages[first...].firstIndex { $0.minY > bottom } ?? pages.count
        return first..<end
    }

    /// The page nearest to a height.
    func page(at height: CGFloat) -> Int {
        min(pages.firstIndex { $0.maxY + Self.gap >= height } ?? pages.count, max(pages.count - 1, 0))
    }

    /// The page that holds most of `rect`, and the part of its slide inside.
    func slidePart(in rect: CGRect) -> (page: Int, rect: CGRect)? {
        var best: (page: Int, rect: CGRect)?
        for index in pages(from: rect.minY, to: rect.maxY) {
            let onPage = rect.offsetBy(dx: -pages[index].minX, dy: -pages[index].minY)
            let part = onPage.intersection(CGRect(origin: .zero, size: slides[index]))
            guard !part.isNull, !part.isEmpty else { continue }
            if let old = best, old.rect.width * old.rect.height >= part.width * part.height { continue }
            best = (index, part)
        }
        return best
    }
}
