//
//  Scribble.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// A line that goes back and forth over something. That is how people cross
/// things out on paper.
package struct Scribble: Sendable {
    package private(set) var bounds: CGRect
    private var line: InkStroke
    /// The outermost points of the line, one after the other.
    private var corners: [CGPoint]
    private let scale: CGFloat
    /// It crosses out whatever lies below it. Fewer times back and forth only
    /// count over the edge of a box, where nobody writes a letter as large.
    package let isStrong: Bool

    /// Four times back and forth can still be a letter.
    private static let runs = 5
    private static let fewest = 3, long: CGFloat = 40

    /// `nil` for every other line. Whether something lies below it is for
    /// `covers` to say.
    /// - Parameters:
    ///   - scale: points on the screen for one on the paper.
    ///   - hasEdges: there are boxes, so a few strokes can mean something too.
    package init?(_ line: InkStroke, scale: CGFloat = 1, hasEdges: Bool = false) {
        let points = line.points
        guard scale > 0, points.count > 8, max(line.bounds.width, line.bounds.height) * scale >= 24 else { return nil }
        // Most of the way goes along one direction, there and back.
        var along: CGFloat = 0, across: CGFloat = 0, length: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let x = b.x - a.x, y = b.y - a.y
            along += x * x - y * y
            across += 2 * x * y
            length += hypot(x, y)
        }
        let angle = atan2(across, along) / 2, ways = points.map { $0.x * cos(angle) + $0.y * sin(angle) }
        guard let low = ways.min(), let high = ways.max(), length > 0 else { return nil }
        let turns = Self.turns(of: ways, atLeast: max(8 / scale, (high - low) * 0.2)), steps = zip(turns, turns.dropFirst()).map { abs($1 - $0) }
        guard let longest = steps.max() else { return nil }
        let strong = steps.count { $0 >= longest * 0.35 }
        guard strong >= Self.runs || (hasEdges && strong >= Self.fewest && longest * scale >= Self.long) else { return nil }
        // Round letters, such as "eee", go around and not back and forth.
        guard steps.reduce(0, +) >= length * 0.76 else { return nil }
        self.line = line
        self.scale = scale
        isStrong = strong >= Self.runs
        bounds = line.bounds
        corners = Self.around(points)
    }

    /// The same line at another place.
    package func moved(by move: CGAffineTransform) -> Scribble {
        guard let line = InkStroke(points: line.points.map { $0.applying(move) }) else { return self }
        var new = self
        new.line = line
        new.bounds = line.bounds
        new.corners = corners.map { $0.applying(move) }
        return new
    }

    /// Where the way turns back, with its beginning and its end.
    private static func turns(of ways: [CGFloat], atLeast least: CGFloat) -> [CGFloat] {
        guard let first = ways.first else { return [] }
        var turns = [first], best = first, isUp: Bool?
        for way in ways {
            guard let up = isUp else {
                if abs(way - first) >= least {
                    isUp = way > first
                    best = way
                }
                continue
            }
            if up ? way > best : way < best {
                best = way
            } else if abs(way - best) >= least {
                turns.append(best)
                best = way
                isUp = !up
            }
        }
        return isUp == nil ? turns : turns + [best]
    }

    // MARK: What lies below it

    /// All of the lines that it crosses out. Nothing without one that lies
    /// well below it.
    package func crossedOut(_ lines: [InkStroke]) -> [Int] {
        guard isStrong else { return [] }
        let edge = min(bounds.width, bounds.height) * 0.3, room = bounds.insetBy(dx: -edge - 1, dy: -edge - 1)
        let near = lines.indices.filter { lines[$0] != line && lines[$0].bounds.insetBy(dx: -1, dy: -1).intersects(room) }
        guard !near.isEmpty, !isSecondLine(over: near.map { lines[$0] }) else { return [] }
        let shares = near.map { share(of: lines[$0]) }
        guard shares.contains(where: { $0 >= 0.75 }) else { return [] }
        let gone = Set(zip(near, shares).filter { $1 >= 0.4 }.map(\.0))
        return near.filter { number in
            // The bar of a "T" can lie just above, and goes with its letter.
            gone.contains(number) || (lines[number].points.allSatisfy { depth(of: $0) >= -edge } && gone.contains { touches(lines[$0], lines[number]) })
        }
    }

    private func touches(_ a: InkStroke, _ b: InkStroke) -> Bool {
        let near = 3 / scale
        guard a.bounds.insetBy(dx: -near, dy: -near).intersects(b.bounds.insetBy(dx: -near, dy: -near)) else { return false }
        return a.points.contains { point in b.points.contains { hypot($0.x - point.x, $0.y - point.y) <= near } }
    }

    /// It goes over the edge of a rectangle: a good part of it lies well inside,
    /// and a good part outside.
    package func crosses(_ rect: CGRect) -> Bool {
        guard rect.intersects(bounds), !rect.contains(bounds) else { return false }
        let deep = min(10 / scale, min(rect.width, rect.height) * 0.2), inner = rect.insetBy(dx: deep, dy: deep)
        var inside: CGFloat = 0, outside: CGFloat = 0, all: CGFloat = 0
        for (a, b) in zip(line.points, line.points.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y), steps = max(Int((length * scale / 4).rounded(.up)), 1)
            all += length
            for step in 0..<steps {
                let share = (CGFloat(step) + 0.5) / CGFloat(steps), point = CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
                if inner.contains(point) { inside += length / CGFloat(steps) } else if !rect.contains(point) { outside += length / CGFloat(steps) }
            }
        }
        return inside >= all * 0.15 && outside >= all * 0.2
    }

    package func covers(_ point: CGPoint) -> Bool { depth(of: point) >= 0 }

    /// How much of a rectangle lies below it, from 0 to 1.
    package func share(of rect: CGRect) -> CGFloat {
        guard rect.width > 0, rect.height > 0, rect.intersects(bounds) else { return 0 }
        let steps = 12
        var inside = 0
        for row in 0..<steps {
            for column in 0..<steps {
                let point = CGPoint(
                    x: rect.minX + rect.width * (CGFloat(column) + 0.5) / CGFloat(steps), y: rect.minY + rect.height * (CGFloat(row) + 0.5) / CGFloat(steps)
                )
                if depth(of: point) >= 0 { inside += 1 }
            }
        }
        return CGFloat(inside) / CGFloat(steps * steps)
    }

    private func share(of other: InkStroke) -> CGFloat {
        let depths = other.points.map(depth), count = CGFloat(max(depths.count, 1)), room = max(4 / scale, min(bounds.width, bounds.height) * 0.08)
        let share = CGFloat(depths.count { $0 >= -room }) / count
        // Whoever shades a shape fills it up to its outline and wants to keep it.
        if other.bounds.width >= bounds.width * 0.8, other.bounds.height >= bounds.height * 0.8 {
            let inner = min(bounds.width, bounds.height) * 0.12
            guard CGFloat(depths.count { $0 >= inner }) / count >= 0.25 else { return 0 }
        }
        return share
    }

    /// Someone only draws a letter once more, exactly over the old one.
    private func isSecondLine(over others: [InkStroke]) -> Bool {
        let near = 3 / scale, old = others.flatMap(\.points), new = line.points
        let close = new.count { point in old.contains { abs($0.x - point.x) <= near && abs($0.y - point.y) <= near } }
        return CGFloat(close) >= CGFloat(new.count) * 0.88
    }

    // MARK: Around it

    /// How far inside the outline, or below zero how far outside.
    private func depth(of point: CGPoint) -> CGFloat {
        var least = CGFloat.infinity
        for (a, b) in zip(corners, corners.dropFirst() + corners.prefix(1)) {
            let x = b.x - a.x, y = b.y - a.y, length = hypot(x, y)
            guard length > 0 else { continue }
            least = min(least, (x * (point.y - a.y) - y * (point.x - a.x)) / length)
        }
        return corners.count > 2 ? least : -.infinity
    }

    private static func around(_ points: [CGPoint]) -> [CGPoint] {
        let sorted = points.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func half(_ points: [CGPoint]) -> [CGPoint] {
            var way: [CGPoint] = []
            for point in points {
                while way.count > 1, let b = way.last, turn(way[way.count - 2], b, point) <= 0 { way.removeLast() }
                way.append(point)
            }
            return Array(way.dropLast())
        }
        return half(sorted) + half(sorted.reversed())
    }

    private static func turn(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
}
