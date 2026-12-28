//
//  InkParts.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// The pieces of ink that do not touch each other. Most signs are one of them,
/// so they tell how much there is to read.
package enum InkParts {
    /// The strokes of each piece, from left to right.
    package static func split(_ strokes: [InkStroke]) -> [[InkStroke]] {
        numbers(strokes).map { $0.map { strokes[$0] } }.sorted { $0.bounds.midX < $1.bounds.midX }
    }

    static func numbers(_ strokes: [InkStroke]) -> [[Int]] {
        // About as much as a pen is wide.
        let near = max(InkLines.letterHeight(of: strokes.map(\.bounds)) * 0.07, 1)
        var group = Array(strokes.indices)
        for a in strokes.indices {
            for b in strokes.indices where b > a && group[a] != group[b] && touch(strokes[a], strokes[b], near: near) {
                let (old, new) = (group[b], group[a])
                for one in group.indices where group[one] == old { group[one] = new }
            }
        }
        return Dictionary(grouping: strokes.indices) { group[$0] }.values.map { $0.sorted() }
    }

    private static func touch(_ a: InkStroke, _ b: InkStroke, near: CGFloat) -> Bool {
        guard a.bounds.insetBy(dx: -near, dy: -near).meets(b.bounds) else { return false }
        return a.points.contains { point in
            guard b.bounds.insetBy(dx: -near, dy: -near).holds(point) else { return false }
            if b.points.count == 1 { return hypot(point.x - b.points[0].x, point.y - b.points[0].y) <= near }
            return zip(b.points, b.points.dropFirst()).contains { distance(point, $0, $1) <= near }
        } || b.points.contains { point in
            guard a.bounds.insetBy(dx: -near, dy: -near).holds(point) else { return false }
            if a.points.count == 1 { return hypot(point.x - a.points[0].x, point.y - a.points[0].y) <= near }
            return zip(a.points, a.points.dropFirst()).contains { distance(point, $0, $1) <= near }
        }
    }

    /// From a point to the line between two others.
    private static func distance(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
        let way = CGPoint(x: end.x - start.x, y: end.y - start.y), length = way.x * way.x + way.y * way.y
        let along = length > 0 ? min(max(((point.x - start.x) * way.x + (point.y - start.y) * way.y) / length, 0), 1) : 0
        return hypot(point.x - start.x - along * way.x, point.y - start.y - along * way.y)
    }
}

/// `intersects` and `contains` leave out rectangles without a height, such as
/// those of straight lines.
private extension CGRect {
    func meets(_ other: CGRect) -> Bool { minX <= other.maxX && other.minX <= maxX && minY <= other.maxY && other.minY <= maxY }
    func holds(_ point: CGPoint) -> Bool { point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY }
}
