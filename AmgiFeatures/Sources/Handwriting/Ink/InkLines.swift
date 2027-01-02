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
    /// Separate writing columns when preparing ink for recognition.
    package static let readingGap: CGFloat = 4.5

    /// The strokes of each line, from top to bottom. Each stroke is in one line.
    package static func split(_ strokes: [InkStroke], gap: CGFloat = .infinity) -> [[InkStroke]] {
        numbers(strokes, gap: gap).map { $0.map { strokes[$0] } }
    }

    /// The same with the numbers of the strokes.
    /// - Parameter gap: how many letters fit between two parts of one line. On
    ///   a page two columns are not one line.
    package static func numbers(_ strokes: [InkStroke], gap: CGFloat = .infinity) -> [[Int]] {
        split(strokes.map(\.bounds), touching: InkParts.numbers(strokes), gap: gap)
    }

    /// - Parameter touching: strokes that are one piece of ink, such as both
    ///   halves of a "3".
    package static func split(_ boxes: [CGRect], touching: [[Int]] = [], gap: CGFloat = .infinity) -> [[Int]] {
        guard !boxes.isEmpty else { return [] }
        let letter = letterHeight(of: boxes)
        var groups = Groups(count: boxes.count)
        for part in touching { for one in part.dropFirst() { groups.join(part[0], one) } }
        for a in boxes.indices {
            for b in boxes.indices where b != a && belong(boxes[a], boxes[b], letter: letter) { groups.join(a, b) }
        }
        var lines = groups.all.map { Line(strokes: $0, rect: around($0, boxes)) }
        joinRows(&lines, letter: letter, gap: gap * letter)
        joinSmall(&lines, boxes, letter: letter)
        joinParts(&lines, boxes, letter: letter)
        joinScripts(&lines, boxes, letter: letter)
        return lines.sorted { ($0.rect.midY, $0.rect.minX) < ($1.rect.midY, $1.rect.minX) }.map { $0.strokes.sorted() }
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
    private static func joinRows(_ lines: inout [Line], letter: CGFloat, gap: CGFloat) {
        join(&lines) { a, b in
            guard max(a.rect.minX, b.rect.minX) - min(a.rect.maxX, b.rect.maxX) < gap else { return false }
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

    /// What hangs on one sign of a formula: the other half of a fraction, the
    /// limits of a sum, a long index. Nobody writes them equally close.
    private static func joinParts(_ lines: inout [Line], _ boxes: [CGRect], letter: CGFloat) {
        join(&lines) { a, b in
            let (part, row) = a.rect.width < b.rect.width ? (a, b) : (b, a)
            guard part.rect.width < max(row.rect.width * 0.7, letter * 1.5) else { return false }
            let own = part.strokes.map { boxes[$0] }, all = row.strokes.map { boxes[$0] }
            return isRest(part.rect, own, of: row.rect, letter: letter)
                || signs(all, letter: letter).contains { hangs(part.rect, own, on: $0.sign, $0.others, letter: letter) }
        }
    }

    /// The squares of "x² + y²" are all at one height, like a row of their own.
    /// But each of them hangs on its own sign, and words below other words
    /// never do that.
    private static func joinScripts(_ lines: inout [Line], _ boxes: [CGRect], letter: CGFloat) {
        var number = 0
        while number < lines.count {
            let own = lines[number], parts = pieces(own.strokes, boxes, letter: letter)
            guard parts.count > 1, own.strokes.allSatisfy({ boxes[$0].height < letter * 1.1 }) else {
                number += 1
                continue
            }
            // Between two rows the nearer one counts.
            let rows = lines.indices.filter { $0 != number }.compactMap { row -> (row: Int, apart: CGFloat)? in
                let rect = lines[row].rect
                guard max(rect.minY, own.rect.minY) - min(rect.maxY, own.rect.maxY) < letter * 1.4 else { return nil }
                let signs = signs(lines[row].strokes.map { boxes[$0] }, letter: letter)
                var sum: CGFloat = 0
                for part in parts {
                    let rects = part.map { boxes[$0] }, around = around(part, boxes)
                    let apart = signs.filter { hangs(around, rects, on: $0.sign, $0.others, letter: letter) }
                        .map { max($0.sign.minY, around.minY) - min($0.sign.maxY, around.maxY) }.min()
                    guard let apart else { return nil }
                    sum += apart
                }
                return (row, sum)
            }
            guard let best = rows.min(by: { $0.apart < $1.apart }) else {
                number += 1
                continue
            }
            lines[best.row].strokes += own.strokes
            lines[best.row].rect = around(lines[best.row].strokes, boxes)
            lines.remove(at: number)
            // The row can hang on another one itself now.
            number = 0
        }
    }

    /// From left to right, with room between them.
    private static func pieces(_ strokes: [Int], _ boxes: [CGRect], letter: CGFloat) -> [[Int]] {
        var pieces: [[Int]] = [], end = -CGFloat.infinity
        for stroke in strokes.sorted(by: { boxes[$0].minX < boxes[$1].minX }) {
            if boxes[stroke].minX - end > letter * 0.6 { pieces.append([]) }
            pieces[pieces.count - 1].append(stroke)
            end = max(end, boxes[stroke].maxX)
        }
        return pieces
    }

    /// Dots at the end: "+ …".
    private static func isRest(_ part: CGRect, _ own: [CGRect], of row: CGRect, letter: CGFloat) -> Bool {
        own.allSatisfy { max($0.width, $0.height) < letter * 0.4 } && part.midY > row.minY && part.midY < row.maxY + letter * 0.2
            && max(part.minX, row.minX) - min(part.maxX, row.maxX) < letter * 5
    }

    /// Each stroke, and the strokes that make one sign together: some write a
    /// sum in two or three of them.
    private static func signs(_ all: [CGRect], letter: CGFloat) -> [(sign: CGRect, others: [CGRect])] {
        var groups = Groups(count: all.count)
        for a in all.indices {
            for b in all.indices where b > a {
                let common = min(all[a].maxX, all[b].maxX) - max(all[a].minX, all[b].minX)
                let apart = max(all[a].minY, all[b].minY) - min(all[a].maxY, all[b].maxY)
                if common > min(all[a].width, all[b].width) * 0.5, apart < letter * 0.25 { groups.join(a, b) }
            }
        }
        let single = all.indices.map { [$0] }, several = groups.all.filter { $0.count > 1 }
        return (single + several).map { sign in
            (around(sign, all), all.indices.filter { !sign.contains($0) }.map { all[$0] })
        }
    }

    private static func hangs(_ part: CGRect, _ own: [CGRect], on sign: CGRect, _ others: [CGRect], letter: CGFloat) -> Bool {
        let isBelow = part.midY > sign.midY
        let apart = isBelow ? part.minY - sign.maxY : sign.minY - part.maxY
        guard apart < letter * 1.4 else { return false }
        let height = own.map(\.height).max() ?? 0
        /// Nothing else is on this side already.
        func isFree(_ from: CGFloat, _ to: CGFloat) -> Bool {
            !others.contains { $0.midX > from && $0.midX < to && (isBelow ? $0.minY > sign.midY : $0.maxY < sign.midY) }
        }

        // The other half of a fraction that has only one so far.
        let isBar = sign.width > letter * 0.8 && sign.height < max(letter * 0.35, sign.width * 0.25)
        if isBar, part.midX > sign.minX - letter * 0.2, part.midX < sign.maxX + letter * 0.2, part.width < sign.width * 1.3 {
            let hasOther = others.contains {
                $0.height > letter * 0.4 && $0.midX > sign.minX && $0.midX < sign.maxX
                    && (isBelow ? $0.maxY < sign.midY + letter * 0.2 : $0.minY > sign.midY - letter * 0.2)
            }
            if hasOther, isFree(sign.minX, sign.maxX) { return true }
        }
        let near = others.filter { $0.midX > part.minX - letter * 0.2 && $0.midX < part.maxX + letter * 0.2 }
        // Small signs over or under a large one that stands alone there.
        if apart < max(letter * 0.95, sign.height * 0.65), sign.height > letter * 0.8, sign.width > letter * 0.4, height < sign.height * 0.85,
           part.width < max(sign.width * 2.4, letter * 3), abs(part.midX - sign.midX) < max(sign.width * 0.6, letter * 0.5),
           !near.contains(where: { $0.height > letter * 0.3 && min($0.maxY, sign.maxY) - max($0.minY, sign.minY) > min($0.height, sign.height) * 0.35 }), isFree(part.minX, part.maxX) {
            return true
        }
        // An index or a power: it begins right behind its sign, and nothing of
        // the row is above or below it.
        return part.minX > sign.midX && part.minX - sign.maxX < letter * 0.8 && apart < letter * 0.5
            && height < max(letter * 1.7, sign.height * 1.15) && sign.height > letter * 0.4 && near.isEmpty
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
            // The joins take the first eligible pair. Use the original
            // stroke order so the same ink is grouped the same way each time.
            return found.values.sorted { $0.lexicographicallyPrecedes($1) }
        }
    }
}
