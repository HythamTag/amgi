//
//  InkStroke.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// One line of the pen: its points in the coordinates of the page.
package struct InkStroke: Hashable, Sendable {
    package let points: [CGPoint]
    package let bounds: CGRect

    /// Shortest distance from a point to a finite stroke segment.
    static func distance(_ point: CGPoint, from a: CGPoint, to b: CGPoint) -> CGFloat {
        let x = b.x - a.x, y = b.y - a.y, length = x * x + y * y
        guard length > 0 else { return hypot(point.x - a.x, point.y - a.y) }
        let share = min(max(((point.x - a.x) * x + (point.y - a.y) * y) / length, 0), 1)
        return hypot(point.x - a.x - x * share, point.y - a.y - y * share)
    }

    /// `nil` without a point.
    package init?(points: [CGPoint]) {
        guard let first = points.first else { return nil }
        var low = first, high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        self.points = points
        bounds = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }
}

package extension [InkStroke] {
    /// Around all of them. A straight line has an empty rectangle, so `union`
    /// would forget it.
    var bounds: CGRect {
        guard let first else { return .null }
        var low = CGPoint(x: first.bounds.minX, y: first.bounds.minY), high = CGPoint(x: first.bounds.maxX, y: first.bounds.maxY)
        for stroke in self {
            low = CGPoint(x: Swift.min(low.x, stroke.bounds.minX), y: Swift.min(low.y, stroke.bounds.minY))
            high = CGPoint(x: Swift.max(high.x, stroke.bounds.maxX), y: Swift.max(high.y, stroke.bounds.maxY))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }
}
