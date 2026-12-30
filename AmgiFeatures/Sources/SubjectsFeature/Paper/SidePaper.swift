//
//  SidePaper.swift
//  SubjectsFeature
//

import CoreGraphics

/// Empty paper beside the slides of a PDF, for notes. It is the same for all
/// pages, or the slides would jump from side to side.
struct SidePaper: Codable, Hashable, Sendable {
    enum Side: CaseIterable, Sendable { case left, right }

    var left: CGFloat = 0
    var right: CGFloat = 0

    /// What someone gets first: half as wide as a slide.
    static let usual = PaperLayout.pageWidth / 2
    static let largest = PaperLayout.pageWidth * 2
    /// From one width to the next. With free widths nobody ever gets both sides
    /// alike.
    static let step = PaperLayout.pageWidth / 8
    static let smallest = step

    var isEmpty: Bool { left == 0 && right == 0 }

    subscript(side: Side) -> CGFloat {
        get { side == .left ? left : right }
        set { if side == .left { left = newValue } else { right = newValue } }
    }

    /// Someone pulls the edge of the slides to another place on a screen that
    /// shows everything from edge to edge.
    /// - Parameter place: from 0 at the left edge of the screen to 1.
    func pulled(_ side: Side, to place: CGFloat) -> SidePaper {
        let place = min(max(place, 0.02), 0.98), gap = PaperLayout.gap, rest = PaperLayout.screenWidth + self[side == .left ? .right : .left]
        let width = switch side {
        case .left: (place * rest - gap) / (1 - place)
        case .right: (gap + left + PaperLayout.pageWidth) / place - rest
        }
        var new = self
        new[side] = Self.near(width)
        return new
    }

    /// Where the edge of the slides is on such a screen, from 0 to 1.
    func place(of side: Side) -> CGFloat {
        let edge = PaperLayout.gap + left + (side == .left ? 0 : PaperLayout.pageWidth)
        return edge / (PaperLayout.screenWidth + left + right)
    }

    /// The nearest step.
    static func near(_ width: CGFloat) -> CGFloat { min(max((width / step).rounded() * step, 0), largest) }

    /// Never narrower than what is written there.
    func atLeast(_ used: SidePaper) -> SidePaper { SidePaper(left: max(left, used.left), right: max(right, used.right)) }

    /// So much of it lies on something that belongs to a page.
    static func needed(for rect: CGRect) -> SidePaper {
        guard !rect.isNull, !rect.isEmpty else { return SidePaper() }
        let room: CGFloat = 20
        return SidePaper(
            left: rect.minX < 0 ? (room - rect.minX).rounded(.up) : 0,
            right: rect.maxX > PaperLayout.pageWidth ? (rect.maxX - PaperLayout.pageWidth + room).rounded(.up) : 0
        )
    }
}

/// What stands beside the slides already, and the page on which it reaches the
/// farthest. "Why does it not become narrower?" has an answer then.
struct SideNeed: Sendable {
    private(set) var paper = SidePaper()
    private(set) var pages: [SidePaper.Side: Int] = [:]

    mutating func add(_ rect: CGRect, on page: Int) {
        let new = SidePaper.needed(for: rect)
        for side in SidePaper.Side.allCases where new[side] > paper[side] {
            paper[side] = new[side]
            pages[side] = page
        }
    }

    /// Up to the next step, so that both sides can still be alike.
    func least(_ side: SidePaper.Side) -> CGFloat { (paper[side] / SidePaper.step).rounded(.up) * SidePaper.step }
}
