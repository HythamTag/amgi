//
//  Rubber.swift
//  Handwriting
//

package import CoreGraphics

/// The way of the eraser. Typed words and formulas are no ink, so PencilKit
/// passes over them.
package struct Rubber: Sendable, Equatable {
    package let points: [CGPoint]
    /// Half as wide as it is.
    package let radius: CGFloat
    package let bounds: CGRect

    package init(_ points: [CGPoint], radius: CGFloat) {
        self.points = points
        self.radius = radius
        var low = points.first ?? .zero, high = low
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        bounds = points.isEmpty ? .null : CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y).insetBy(dx: -radius, dy: -radius)
    }

    /// The same way in other coordinates.
    package func moved(by move: CGAffineTransform) -> Rubber {
        Rubber(points.map { $0.applying(move) }, radius: radius * abs(move.a))
    }

    package func touches(_ rect: CGRect) -> Bool {
        guard bounds.intersects(rect) else { return false }
        let area = rect.insetBy(dx: -radius, dy: -radius)
        if points.count == 1 { return area.contains(points[0]) }
        return zip(points, points.dropFirst()).contains { Self.crosses($0, $1, area) }
    }

    /// Whether it comes as close to a line of the pen as it is wide.
    package func touches(_ line: [CGPoint]) -> Bool {
        let room = radius * radius
        for point in line where bounds.contains(point) {
            if points.count == 1 {
                if Self.distance(point, points[0], points[0]) <= room { return true }
            } else if zip(points, points.dropFirst()).contains(where: { Self.distance(point, $0, $1) <= room }) {
                return true
            }
        }
        return false
    }

    /// Squared, from a point to the way between two others.
    private static func distance(_ point: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let x = b.x - a.x, y = b.y - a.y, length = x * x + y * y
        let part = length > 0 ? min(max(((point.x - a.x) * x + (point.y - a.y) * y) / length, 0), 1) : 0
        let away = CGPoint(x: a.x + part * x - point.x, y: a.y + part * y - point.y)
        return away.x * away.x + away.y * away.y
    }

    /// Cuts the way at the four sides, until something of it is left inside.
    private static func crosses(_ a: CGPoint, _ b: CGPoint, _ rect: CGRect) -> Bool {
        var from: CGFloat = 0, to: CGFloat = 1
        let x = b.x - a.x, y = b.y - a.y
        for (way, room) in [(-x, a.x - rect.minX), (x, rect.maxX - a.x), (-y, a.y - rect.minY), (y, rect.maxY - a.y)] {
            if way == 0 {
                if room < 0 { return false }
            } else if way < 0 {
                from = max(from, room / way)
            } else {
                to = min(to, room / way)
            }
            if from > to { return false }
        }
        return true
    }
}
