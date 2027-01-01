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
        return a.points.contains { b.bounds.insetBy(dx: -near, dy: -near).holds($0) && b.distance(to: $0) <= near }
            || b.points.contains { a.bounds.insetBy(dx: -near, dy: -near).holds($0) && a.distance(to: $0) <= near }
    }
}

/// `intersects` and `contains` leave out rectangles without a height, such as
/// those of straight lines.
private extension CGRect {
    func meets(_ other: CGRect) -> Bool { minX <= other.maxX && other.minX <= maxX && minY <= other.maxY && other.minY <= maxY }
    func holds(_ point: CGPoint) -> Bool { point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY }
}
