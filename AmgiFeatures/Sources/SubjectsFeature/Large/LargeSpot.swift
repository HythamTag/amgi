//
//  LargeSpot.swift
//  SubjectsFeature
//

import CoreGraphics

/// A piece of a page that someone writes on in large. Everything is in the
/// coordinates of the page.
struct LargeSpot: Equatable, Sendable {
    /// So much larger than on the page.
    static let zoom: CGFloat = 3
    /// The part on the right. A line that ends there leads on.
    static let zone: CGFloat = 0.22

    let page: Int
    private(set) var rect: CGRect
    /// Where the next line starts.
    private(set) var margin: CGFloat

    /// - Parameter middle: `rect` lies around it, but starts near the left
    ///   edge of a sheet: that is where people begin to write.
    init(page: Int, middle: CGPoint, size: CGSize, in paper: CGSize, isBoard: Bool) {
        self.page = page
        let start = isBoard ? middle.x - size.width / 2 : 40
        rect = CGRect(x: start, y: middle.y - size.height / 2, width: size.width, height: size.height)
        margin = 0
        move(to: rect.origin, in: paper)
    }

    /// To a place that someone chose.
    mutating func move(to corner: CGPoint, in paper: CGSize) {
        put(corner, in: paper)
        margin = rect.minX
    }

    private mutating func put(_ corner: CGPoint, in paper: CGSize) {
        rect.origin = CGPoint(
            x: min(max(corner.x, 0), max(paper.width - rect.width, 0)), y: min(max(corner.y, 0), max(paper.height - rect.height, 0))
        )
    }

    /// Another size of the panel.
    mutating func resize(to size: CGSize, in paper: CGSize) {
        guard size.width > 0, size.height > 0, size != rect.size else { return }
        rect.size = size
        put(rect.origin, in: paper)
    }

    /// The end of the page: there is nothing more to the right.
    func isAtEnd(in paper: CGSize) -> Bool { rect.maxX >= paper.width - 0.5 }

    /// After a line that ended in the part on the right: what was written last
    /// stays in sight on the left.
    /// - Returns: whether it went on.
    @discardableResult
    mutating func follow(_ line: CGRect, in paper: CGSize) -> Bool {
        guard !isAtEnd(in: paper), line.intersects(rect), line.maxX > rect.maxX - rect.width * Self.zone else { return false }
        put(CGPoint(x: line.maxX - rect.width * 0.25, y: rect.minY), in: paper)
        return true
    }

    mutating func goOn(in paper: CGSize) { put(CGPoint(x: rect.minX + rect.width * 0.7, y: rect.minY), in: paper) }

    mutating func goBack(in paper: CGSize) {
        put(CGPoint(x: rect.minX - rect.width * 0.7, y: rect.minY), in: paper)
        margin = min(margin, rect.minX)
    }

    mutating func nextLine(in paper: CGSize) { put(CGPoint(x: margin, y: rect.minY + rect.height * 0.8), in: paper) }
}
