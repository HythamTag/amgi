//
//  InkLines.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// Finds the lines in a piece of writing. A reader takes one line at a time.
///
/// Strokes beside each other belong together when they are at the same height.
/// What is above or below only belongs to a line in a formula: over and under
/// a fraction bar, or as the limits of a sum.
package enum InkLines {
    /// The strokes of each line, from top to bottom. Each stroke is in one line.
    package static func split(_ strokes: [InkStroke]) -> [[InkStroke]] {
        split(strokes.map(\.bounds)).map { $0.map { strokes[$0] } }
    }

    package static func split(_ boxes: [CGRect]) -> [[Int]] {
        guard !boxes.isEmpty else { return [] }
        let letter = letterHeight(of: boxes)
        var groups = Groups(count: boxes.count)
        for a in boxes.indices {
            for b in boxes.indices where b != a && belong(boxes[a], boxes[b], letter: letter) { groups.join(a, b) }
        }
        var lines = groups.all.map { Line(strokes: $0, rect: around($0, boxes)) }
        joinRows(&lines, letter: letter)
        joinSmall(&lines, boxes, letter: letter)
        return lines.sorted { $0.rect.midY < $1.rect.midY }.map { $0.strokes.sorted() }
    }

    private struct Line {
        var strokes: [Int]
        var rect: CGRect
    }

    /// How tall a usual letter is. Dots, bars and brackets are no letters.
    package static func letterHeight(of boxes: [CGRect]) -> CGFloat {
        guard !boxes.isEmpty else { return 1 }
        let heights = boxes.map(\.height).sorted()
        let tall = heights[min(heights.count * 3 / 4, heights.count - 1)]
        let letters = heights.filter { $0 > tall * 0.35 && $0 < tall * 1.6 }
        return max(letters.isEmpty ? tall : letters[letters.count / 2], boxes.map(\.width).max().map { $0 / 40 } ?? 1, 1)
    }

    // MARK: Two strokes

    private static func belong(_ a: CGRect, _ b: CGRect, letter: CGFloat) -> Bool {
        let aside = max(a.minX, b.minX) - min(a.maxX, b.maxX)
        let apart = max(a.minY, b.minY) - min(a.maxY, b.maxY)
        // Beside each other or on each other.
        if aside < letter * 2.5, apart < 0 {
            let common = -apart, smaller = min(a.height, b.height)
            if common >= smaller * 0.35 { return true }
        }
        // A bar or a dot has no height that could overlap.
        if aside < letter * 2.5, min(a.height, b.height) < letter * 0.3 {
            let (flat, other) = a.height < b.height ? (a, b) : (b, a)
            if flat.midY > other.minY, flat.midY < other.maxY { return true }
        }
        return isOverBar(a, b, letter: letter) || isOverBar(b, a, letter: letter)
            || isLimit(a, of: b, letter: letter) || isLimit(b, of: a, letter: letter)
    }

    /// Above or below the bar of a fraction, or of a mean.
    private static func isOverBar(_ part: CGRect, _ bar: CGRect, letter: CGFloat) -> Bool {
        guard bar.height < max(letter * 0.35, bar.width * 0.2), bar.width > letter * 0.5, part.midX > bar.minX - letter * 0.3,
              part.midX < bar.maxX + letter * 0.3, part.width < bar.width * 1.4 else { return false }
        let apart = max(part.minY - bar.maxY, bar.minY - part.maxY)
        // A "1" alone often floats high above the middle of a long bar.
        let isInMiddle = bar.width > letter * 2 && part.width < bar.width * 0.5 && abs(part.midX - bar.midX) < bar.width * 0.2
        return apart < min(letter * (isInMiddle ? 1.2 : 0.75), bar.width * 0.8)
    }

    /// Small signs right above or below a big one, as the limits of a sum.
    private static func isLimit(_ part: CGRect, of big: CGRect, letter: CGFloat) -> Bool {
        guard big.height > letter * 1.2, part.height < big.height * 0.6, part.midX > big.minX - letter * 0.8,
              part.midX < big.maxX + letter * 0.8 else { return false }
        let apart = max(part.minY - big.maxY, big.minY - part.maxY)
        return apart < letter * 0.5
    }

    // MARK: Groups

    /// Parts of one row can be far from each other.
    private static func joinRows(_ lines: inout [Line], letter: CGFloat) {
        join(&lines) { a, b in
            let common = min(a.rect.maxY, b.rect.maxY) - max(a.rect.minY, b.rect.minY)
            return common > min(a.rect.height, b.rect.height) * 0.5 && common > letter * 0.3
        }
    }

    /// A dot, a hat or a small index alone is no line, and neither is what
    /// stands under "lim".
    private static func joinSmall(_ lines: inout [Line], _ boxes: [CGRect], letter: CGFloat) {
        join(&lines) { a, b in
            let (small, big) = a.rect.width * a.rect.height < b.rect.width * b.rect.height ? (a, b) : (b, a)
            guard small.rect.width < max(big.rect.width * 0.35, letter) else { return false }
            let height = small.strokes.map { boxes[$0].height }.max() ?? 0
            let reach = height < letter * 0.4 ? 0.8 : height < letter * 0.85 ? 0.5 : 0.3
            return small.strokes.contains { one in
                big.strokes.contains { other in
                    let one = boxes[one], other = boxes[other]
                    let aside = max(one.minX, other.minX) - min(one.maxX, other.maxX)
                    let apart = max(one.minY, other.minY) - min(one.maxY, other.maxY)
                    return aside < letter * 0.9 && apart < letter * reach
                }
            }
        }
    }

    /// Until no two of them belong together.
    private static func join(_ lines: inout [Line], when belong: (Line, Line) -> Bool) {
        var isDone = false
        while !isDone {
            isDone = true
            search: for a in lines.indices {
                for b in lines.indices where b > a && belong(lines[a], lines[b]) {
                    let other = lines.remove(at: b)
                    let low = CGPoint(x: min(lines[a].rect.minX, other.rect.minX), y: min(lines[a].rect.minY, other.rect.minY))
                    let high = CGPoint(x: max(lines[a].rect.maxX, other.rect.maxX), y: max(lines[a].rect.maxY, other.rect.maxY))
                    lines[a].strokes += other.strokes
                    lines[a].rect = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
                    isDone = false
                    break search
                }
            }
        }
    }

    private static func around(_ strokes: [Int], _ boxes: [CGRect]) -> CGRect {
        let parts = strokes.map { boxes[$0] }
        let left = parts.map(\.minX).min() ?? 0, top = parts.map(\.minY).min() ?? 0
        return CGRect(x: left, y: top, width: (parts.map(\.maxX).max() ?? 0) - left, height: (parts.map(\.maxY).max() ?? 0) - top)
    }

    private struct Groups {
        private var parent: [Int]

        init(count: Int) { parent = Array(0..<count) }

        private mutating func root(_ one: Int) -> Int {
            var one = one
            while parent[one] != one {
                parent[one] = parent[parent[one]]
                one = parent[one]
            }
            return one
        }

        mutating func join(_ a: Int, _ b: Int) { parent[root(a)] = root(b) }

        var all: [[Int]] {
            var copy = self, found: [Int: [Int]] = [:]
            for one in parent.indices { found[copy.root(one), default: []].append(one) }
            return Array(found.values)
        }
    }
}
