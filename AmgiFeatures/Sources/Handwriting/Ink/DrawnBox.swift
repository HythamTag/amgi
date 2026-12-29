//
//  DrawnBox.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// How much a drawing has to look like a box to become one.
package enum BoxCare: String, CaseIterable, Identifiable, Sendable {
    /// Crooked lines and small gaps are fine.
    case easy
    case normal
    /// Only when the pen stands still at the end.
    case careful

    package static let key = "map.pen.boxes"
    package var id: String { rawValue }

    fileprivate struct Rules {
        /// How far from a side a line can be: a part of the shorter side, within
        /// these points on the screen.
        let near: CGFloat, least: CGFloat, most: CGFloat
        /// Of a hundred points so many have to be near a side.
        let close: Int
        /// Of ten parts of a side, and of forty in all.
        let side: Int, all: Int
        /// Between the beginning and the end of a round line, and what it has to
        /// be around and as long as.
        let gap: CGFloat, area: CGFloat, length: ClosedRange<CGFloat>
    }

    fileprivate var rules: Rules {
        switch self {
        case .easy: Rules(near: 0.26, least: 10, most: 48, close: 78, side: 5, all: 27, gap: 0.45, area: 0.55, length: 0.6...1.6)
        case .normal, .careful: Rules(near: 0.18, least: 7, most: 36, close: 86, side: 7, all: 34, gap: 0.3, area: 0.62, length: 0.7...1.4)
        }
    }
}

/// A rectangle or a loop that someone draws with one line, or with one for each
/// side.
package enum DrawnBox {
    /// - Parameters:
    ///   - lines: with points close to each other.
    ///   - scale: points on the screen for one on the paper. A hand is as steady
    ///     on a small map as on a large one.
    package static func rect(of lines: [[CGPoint]], scale: CGFloat, care: BoxCare) -> CGRect? {
        let points = lines.flatMap(\.self), rect = around(points)
        guard scale > 0, rect.width * scale >= 70, rect.height * scale >= 34 else { return nil }
        return isRectangle(points, rect, scale, care.rules) || (lines.count == 1 && isLoop(points, rect, care.rules)) ? rect : nil
    }

    /// All of it is close to the four sides, and no side has a large hole.
    private static func isRectangle(_ points: [CGPoint], _ rect: CGRect, _ scale: CGFloat, _ rules: BoxCare.Rules) -> Bool {
        let near = min(max(min(rect.width, rect.height) * rules.near, rules.least / scale), rules.most / scale), parts = 10
        var close = 0, sides = Array(repeating: Set<Int>(), count: 4)
        for point in points {
            let across = min(Int((point.x - rect.minX) / rect.width * CGFloat(parts)), parts - 1)
            let down = min(Int((point.y - rect.minY) / rect.height * CGFloat(parts)), parts - 1)
            var isClose = false
            for (side, (distance, part)) in [
                (point.y - rect.minY, across), (rect.maxY - point.y, across), (point.x - rect.minX, down), (rect.maxX - point.x, down),
            ].enumerated() where distance <= near {
                sides[side].insert(part)
                isClose = true
            }
            if isClose { close += 1 }
        }
        return close * 100 >= points.count * rules.close && sides.allSatisfy { $0.count >= rules.side }
            && sides.reduce(0) { $0 + $1.count } >= rules.all
    }

    /// One round line that comes back to where it began.
    private static func isLoop(_ points: [CGPoint], _ rect: CGRect, _ rules: BoxCare.Rules) -> Bool {
        guard let first = points.first, let last = points.last,
              hypot(first.x - last.x, first.y - last.y) <= max(rect.width, rect.height) * rules.gap else { return false }
        var area: CGFloat = 0, length: CGFloat = 0, before = last
        for (number, point) in points.enumerated() {
            area += before.x * point.y - point.x * before.y
            if number > 0 { length += hypot(point.x - before.x, point.y - before.y) }
            before = point
        }
        let round = 2 * (rect.width + rect.height)
        return abs(area) / 2 >= rect.width * rect.height * rules.area && rules.length.contains(length / round)
    }

    private static func around(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var low = first, high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }
}
