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

    /// The printed part of each page, by its number.
    let slides: [CGSize]
    /// The numbers of the pages from the first to the last. Only own pages in a
    /// PDF stand somewhere else than their number says, and the deleted ones
    /// among them nowhere.
    let order: [Int]
    /// Each page with its extra paper below. What lies beside it is in `side`.
    let pages: [CGRect]
    let side: SidePaper
    let size: CGSize
    /// Only one page, and it goes to the edges of the screen.
    let isBoard: Bool

    init(board: CGSize) {
        slides = [board]
        order = [0]
        pages = [CGRect(origin: .zero, size: board)]
        side = SidePaper()
        size = board
        isBoard = true
    }

    init(slides: [CGSize], space: [Int: CGFloat] = [:], side: SidePaper = SidePaper(), order: [Int]? = nil) {
        self.slides = slides
        self.side = side
        self.order = order ?? Array(slides.indices)
        var top = Self.gap
        var pages = slides.map { CGRect(x: Self.gap + side.left, y: 0, width: $0.width, height: 0) }
        for number in self.order {
            pages[number].origin.y = top
            pages[number].size.height = slides[number].height + (space[number] ?? 0)
            top = pages[number].maxY + Self.gap
        }
        self.pages = pages
        size = CGSize(width: Self.screenWidth + side.left + side.right, height: top)
        isBoard = false
    }

    /// All the paper of a page, seen from the top left corner of its slide. What
    /// lies on the left of the slide has places below zero.
    func paper(of page: Int) -> CGRect {
        guard pages.indices.contains(page) else { return .zero }
        return CGRect(x: -side.left, y: 0, width: pages[page].width + side.left + side.right, height: pages[page].height)
    }

    /// The zoom that shows everything from edge to edge.
    var zoomOfWidth: CGFloat { Self.screenWidth / max(size.width, 1) }

    /// Size on paper of a page with this size in the PDF.
    static func slide(for size: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: pageWidth, height: pageWidth) }
        return CGSize(width: pageWidth, height: pageWidth * size.height / size.width)
    }

    /// Pages that a stretch from `top` to `bottom` touches.
    func pages(from top: CGFloat, to bottom: CGFloat) -> [Int] {
        order.filter { pages[$0].maxY >= top && pages[$0].minY <= bottom }
    }

    /// The page nearest to a height.
    func page(at height: CGFloat) -> Int {
        order.first { pages[$0].maxY + Self.gap >= height } ?? order.last ?? 0
    }

    /// The page that holds most of `rect`, and the part of its paper inside.
    func part(in rect: CGRect) -> (page: Int, rect: CGRect)? {
        var best: (page: Int, rect: CGRect)?
        for index in pages(from: rect.minY, to: rect.maxY) {
            let onPage = rect.offsetBy(dx: -pages[index].minX, dy: -pages[index].minY)
            let part = onPage.intersection(paper(of: index))
            guard !part.isNull, !part.isEmpty else { continue }
            if let old = best, old.rect.width * old.rect.height >= part.width * part.height { continue }
            best = (index, part)
        }
        return best
    }
}
