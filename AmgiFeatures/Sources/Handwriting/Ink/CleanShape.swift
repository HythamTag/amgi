//
//  CleanShape.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// What someone meant to draw: a straight line, a path with corners, a circle
/// or a shape with three or four sides.
package enum CleanShape: Equatable, Sendable {
    /// Two points are one straight line.
    case path([CGPoint])
    case arrow(tail: CGPoint, tip: CGPoint, left: CGPoint, right: CGPoint)
    case closed([CGPoint])
    /// `turn` is the angle of its `width`.
    case ellipse(center: CGPoint, width: CGFloat, height: CGFloat, turn: CGFloat)

    /// `nil` for a drawing that is none of them. That stays as it is.
    /// - Parameter scale: points on the screen for one on the paper.
    package init?(_ points: [CGPoint], scale: CGFloat = 1) {
        guard scale > 0, let line = InkStroke(points: points) else { return nil }
        let points = Self.even(points, count: 96), size = hypot(line.bounds.width, line.bounds.height)
        // Whoever rests at the end of a letter still writes.
        guard points.count > 8, size * scale >= 48, let first = points.first, let last = points.last else { return nil }
        let length = Self.length(points)
        if let arrow = Self.arrow(points, size: size) {
            self = arrow
        } else if let straight = Self.straight(points, length) {
            self = straight
        } else if Self.distance(first, last) <= max(length * 0.14, min(18 / scale, length * 0.25)) {
            guard let shape = Self.round(points, size) else { return nil }
            self = shape
        } else {
            guard let path = Self.path(points, size) else { return nil }
            self = path
        }
    }

    // MARK: Open

    private static func straight(_ points: [CGPoint], _ length: CGFloat) -> CleanShape? {
        guard let first = points.first, let last = points.last else { return nil }
        let away = distance(first, last)
        guard away > 0, length <= away * 1.12, points.allSatisfy({ distance($0, from: first, to: last) <= away * 0.06 }) else { return nil }
        return .path(levelled([first, last]))
    }

    /// One stroke that follows the shaft and doubles back at the tip for the second wing.
    private static func arrow(_ points: [CGPoint], size: CGFloat) -> CleanShape? {
        let corners = corners(of: points, within: size * 0.035)
        guard corners.count == 5, isClose(points, to: corners, size * 0.035) else { return nil }
        return arrow(corners) ?? arrow(Array(corners.reversed()))
    }

    private static func arrow(_ corners: [CGPoint]) -> CleanShape? {
        let tail = corners[0], tip = Self.middle(of: [corners[1], corners[3]])
        let shaft = distance(tail, tip)
        guard shaft > 0, distance(corners[1], corners[3]) <= shaft * 0.1 else { return nil }
        let x = (tip.x - tail.x) / shaft, y = (tip.y - tail.y) / shaft
        func wing(_ point: CGPoint) -> (back: CGFloat, side: CGFloat) {
            let dx = point.x - tip.x, dy = point.y - tip.y
            return (-dx * x - dy * y, -dx * y + dy * x)
        }
        let one = wing(corners[2]), two = wing(corners[4])
        guard one.side * two.side < 0,
              [one, two].allSatisfy({ (shaft * 0.08...shaft * 0.5).contains($0.back) && (0.25...1.8).contains(abs($0.side) / $0.back) })
        else { return nil }
        let clean = levelled([tail, tip])
        let start = clean[0], end = clean[1], length = distance(start, end)
        let dx = (end.x - start.x) / length, dy = (end.y - start.y) / length
        let back = (one.back + two.back) / 2, side = (abs(one.side) + abs(two.side)) / 2
        let center = CGPoint(x: end.x - back * dx, y: end.y - back * dy)
        return .arrow(tail: start, tip: end,
                      left: CGPoint(x: center.x - side * dy, y: center.y + side * dx),
                      right: CGPoint(x: center.x + side * dy, y: center.y - side * dx))
    }

    /// Straight pieces with corners between them, such as two axes.
    private static func path(_ points: [CGPoint], _ size: CGFloat) -> CleanShape? {
        let corners = corners(of: points, within: size * 0.07)
        guard (3...5).contains(corners.count), isClose(points, to: corners, size * 0.015) else { return nil }
        return .path(levelled(corners))
    }

    // MARK: Closed

    private static func round(_ points: [CGPoint], _ size: CGFloat) -> CleanShape? {
        let ellipse = ellipse(around: points), roundness = ellipse.map { miss(points, $0.outline) / size } ?? .infinity
        var best: (shape: CleanShape, miss: CGFloat)?
        for corners in [sides(points, size * 0.09), sides(points, size * 0.13)] where (3...4).contains(corners.count) {
            let shape = CleanShape.closed(corners), miss = miss(points, shape.outline) / size
            if best.map({ miss < $0.miss }) != false { best = (shape, miss) }
        }
        if let best, best.miss < 0.035, best.miss < roundness * 0.9 {
            guard case .closed(let corners) = best.shape else { return nil }
            return .closed(corners.count == 4 ? rectangle(corners) : levelled(corners, isClosed: true))
        }
        return roundness < 0.035 ? ellipse : nil
    }

    /// The corners of a closed line. It can begin in the middle of a side.
    private static func sides(_ points: [CGPoint], _ room: CGFloat) -> [CGPoint] {
        let middle = middle(of: points)
        guard let start = points.indices.max(by: { distance(points[$0], middle) < distance(points[$1], middle) }) else { return [] }
        // The two ends meet, or one runs past the other.
        let turned = Array(points[start...] + points[..<start]) + [points[start]]
        guard let far = turned.indices.max(by: { distance(turned[$0], turned[0]) < distance(turned[$1], turned[0]) }), far > 0 else { return [] }
        var corners = Array(corners(of: Array(turned[...far]), within: room).dropLast() + corners(of: Array(turned[far...]), within: room).dropLast())
        // A corner that hardly turns is none, and neither is one beside another.
        var isDone = false
        while !isDone, corners.count > 3 {
            isDone = true
            for number in corners.indices {
                let before = corners[(number + corners.count - 1) % corners.count], after = corners[(number + 1) % corners.count]
                guard abs(turn(before, corners[number], after)) < 0.42 || distance(corners[number], after) < room * 1.2 else { continue }
                corners.remove(at: number)
                isDone = false
                break
            }
        }
        return corners
    }

    /// With four corners that are nearly right it is a rectangle.
    private static func rectangle(_ corners: [CGPoint]) -> [CGPoint] {
        let isRight = corners.indices.allSatisfy { number in
            abs(abs(turn(corners[(number + 3) % 4], corners[number], corners[(number + 1) % 4])) - .pi / 2) < 0.3
        }
        guard isRight else { return levelled(corners, isClosed: true) }
        // All four sides say how it lies.
        var x = 0.0, y = 0.0
        for number in 0..<4 {
            let a = corners[number], b = corners[(number + 1) % 4], angle = 4 * atan2(b.y - a.y, b.x - a.x), length = distance(a, b)
            x += length * cos(angle)
            y += length * sin(angle)
        }
        var angle = atan2(y, x) / 4
        if abs(angle) < 0.13 { angle = 0 }
        let middle = middle(of: corners)
        func side(_ a: Int, _ b: Int) -> CGFloat { distance(corners[a], corners[b]) }
        let isLying = abs(cos(atan2(corners[1].y - corners[0].y, corners[1].x - corners[0].x) - angle)) > 0.7
        let one = (side(0, 1) + side(2, 3)) / 2, other = (side(1, 2) + side(3, 0)) / 2
        var width = isLying ? one : other, height = isLying ? other : one
        if max(width, height) < min(width, height) * 1.08 {
            width = (width + height) / 2
            height = width
        }
        return [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { right, down in
            let x = right * width / 2, y = down * height / 2
            return CGPoint(x: middle.x + x * cos(angle) - y * sin(angle), y: middle.y + x * sin(angle) + y * cos(angle))
        }
    }

    private static func ellipse(around points: [CGPoint]) -> CleanShape? {
        let rough = middle(of: points)
        var xx = 0.0, yy = 0.0, xy = 0.0
        for point in points {
            let x = point.x - rough.x, y = point.y - rough.y
            xx += x * x
            yy += y * y
            xy += x * y
        }
        var turn = atan2(2 * xy, xx - yy) / 2
        func size(_ turn: CGFloat) -> (center: CGPoint, width: CGFloat, height: CGFloat) {
            let along = points.map { ($0.x - rough.x) * cos(turn) + ($0.y - rough.y) * sin(turn) }
            let across = points.map { ($0.y - rough.y) * cos(turn) - ($0.x - rough.x) * sin(turn) }
            let (a, b) = (along.min() ?? 0, along.max() ?? 0), (c, d) = (across.min() ?? 0, across.max() ?? 0), x = (a + b) / 2, y = (c + d) / 2
            return (CGPoint(x: rough.x + x * cos(turn) - y * sin(turn), y: rough.y + x * sin(turn) + y * cos(turn)), b - a, d - c)
        }
        var found = size(turn)
        guard min(found.width, found.height) > 0 else { return nil }
        let isCircle = max(found.width, found.height) < min(found.width, found.height) * 1.18
        // Nearly level is meant to be level.
        let level = (turn / (.pi / 2)).rounded() * .pi / 2
        if isCircle || abs(turn - level) < 0.2 {
            turn = isCircle ? 0 : level
            found = size(turn)
        }
        if isCircle {
            found.width = (found.width + found.height) / 2
            found.height = found.width
        }
        return .ellipse(center: found.center, width: found.width, height: found.height, turn: turn)
    }

    // MARK: Level

    /// A side that is nearly level or upright is meant so. The longest one
    /// decides first.
    private static func levelled(_ corners: [CGPoint], isClosed: Bool = false) -> [CGPoint] {
        var corners = corners
        let sides = corners.indices.dropLast(isClosed ? 0 : 1).map { ($0, ($0 + 1) % corners.count) }
        var isFixed: Set<Int> = []
        for (a, b) in sides.sorted(by: { distance(corners[$0.0], corners[$0.1]) > distance(corners[$1.0], corners[$1.1]) }) {
            let x = abs(corners[a].x - corners[b].x), y = abs(corners[a].y - corners[b].y)
            guard min(x, y) <= max(x, y) * 0.09 else { continue }
            let isUpright = y > x
            func place(_ corner: Int) -> CGFloat { isUpright ? corners[corner].x : corners[corner].y }
            let new = isFixed.contains(a) ? place(a) : isFixed.contains(b) ? place(b) : (place(a) + place(b)) / 2
            for corner in [a, b] { if isUpright { corners[corner].x = new } else { corners[corner].y = new } }
            isFixed.formUnion([a, b])
        }
        return corners
    }

    // MARK: Its outline

    /// Points on it, close to each other. Its corners are among them.
    package var outline: [CGPoint] { pieces.flatMap(\.self) }

    /// One list of points for each side. A round shape has only one.
    package var pieces: [[CGPoint]] {
        switch self {
        case .path(let corners): return zip(corners, corners.dropFirst()).map(Self.side)
        case .arrow(let tail, let tip, let left, let right):
            return [Self.side(tail, tip), Self.side(tip, left), Self.side(left, tip), Self.side(tip, right)]
        case .closed(let corners): return zip(corners, corners.dropFirst() + corners.prefix(1)).map(Self.side)
        case .ellipse(let center, let width, let height, let turn):
            return [(0...72).map { step in
                let angle = CGFloat(step) / 72 * 2 * .pi, x = cos(angle) * width / 2, y = sin(angle) * height / 2
                return CGPoint(x: center.x + x * cos(turn) - y * sin(turn), y: center.y + x * sin(turn) + y * cos(turn))
            }]
        }
    }

    private static func side(_ a: CGPoint, _ b: CGPoint) -> [CGPoint] {
        let steps = max(Int((distance(a, b) / 6).rounded(.up)), 2)
        return (0...steps).map { step in
            let share = CGFloat(step) / CGFloat(steps)
            return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }
    }

    // MARK: Measuring

    /// The same way with points at equal distances.
    private static func even(_ points: [CGPoint], count: Int) -> [CGPoint] {
        let length = length(points)
        guard length > 0, let first = points.first, let last = points.last else { return points }
        let step = length / CGFloat(count - 1)
        var even = [first], before = first, left = step
        for point in points.dropFirst() {
            var away = distance(before, point)
            while away >= left, away > 0 {
                before = CGPoint(x: before.x + (point.x - before.x) * left / away, y: before.y + (point.y - before.y) * left / away)
                even.append(before)
                away = distance(before, point)
                left = step
            }
            left -= away
            before = point
        }
        return even.count < count ? even + [last] : even
    }

    private static func corners(of points: [CGPoint], within room: CGFloat) -> [CGPoint] {
        guard points.count > 2, let first = points.first, let last = points.last else { return points }
        let inner = points.indices.dropFirst().dropLast()
        guard let far = inner.max(by: { distance(points[$0], from: first, to: last) < distance(points[$1], from: first, to: last) }),
              distance(points[far], from: first, to: last) > room else { return [first, last] }
        return corners(of: Array(points[...far]), within: room).dropLast() + corners(of: Array(points[far...]), within: room)
    }

    /// A curve is never far from its corners either, but it bends between them.
    private static func isClose(_ points: [CGPoint], to corners: [CGPoint], _ room: CGFloat) -> Bool {
        let sides = zip(corners, corners.dropFirst()).map { (a: $0, b: $1, room: max(distance($0, $1) * 0.05, room)) }
        return points.allSatisfy { point in sides.contains { distance(point, from: $0.a, to: $0.b) <= $0.room } }
    }

    /// How far the points are from the outline on average, and the outline
    /// from the points.
    private static func miss(_ points: [CGPoint], _ outline: [CGPoint]) -> CGFloat {
        func away(_ some: [CGPoint], _ others: [CGPoint]) -> CGFloat {
            some.reduce(0) { sum, point in sum + (others.map { distance($0, point) }.min() ?? 0) } / CGFloat(max(some.count, 1))
        }
        return max(away(points, outline), away(outline, points))
    }

    private static func middle(of points: [CGPoint]) -> CGPoint {
        let sum = points.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }, count = CGFloat(max(points.count, 1))
        return CGPoint(x: sum.x / count, y: sum.y / count)
    }

    /// How much the way turns at `b`.
    private static func turn(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
        let turn = atan2(c.y - b.y, c.x - b.x) - atan2(b.y - a.y, b.x - a.x)
        return atan2(sin(turn), cos(turn))
    }

    private static func length(_ points: [CGPoint]) -> CGFloat { zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) } }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    private static func distance(_ point: CGPoint, from a: CGPoint, to b: CGPoint) -> CGFloat {
        let x = b.x - a.x, y = b.y - a.y, length = x * x + y * y
        guard length > 0 else { return distance(point, a) }
        let share = min(max(((point.x - a.x) * x + (point.y - a.y) * y) / length, 0), 1)
        return distance(point, CGPoint(x: a.x + x * share, y: a.y + y * share))
    }
}
