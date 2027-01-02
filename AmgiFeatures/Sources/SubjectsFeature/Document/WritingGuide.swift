//
//  WritingGuide.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import PencilKit

/// Straightens a line of writing, snaps its baseline to the guides and puts
/// each letter back on that baseline. Descenders stay below it.
enum WritingGuide {
    /// What one line of writing does.
    struct Alignment {
        /// The strokes of the line that move together.
        var indices: [Int]
        /// The turn and the snap of the whole line.
        var transform: CGAffineTransform
        /// How far the baseline went up or down to the guide.
        var offset: CGFloat
        /// How much the line turned, in radians.
        var angle: CGFloat
        /// A small extra move of one glyph after `transform`, for a letter
        /// that was written too high or too low.
        var shifts: [Int: CGFloat] = [:]

        func movement(for index: Int) -> CGAffineTransform {
            guard let shift = shifts[index], abs(shift) > 0.0001 else { return transform }
            return transform.concatenating(CGAffineTransform(translationX: 0, y: shift))
        }

        var largestShift: CGFloat { shifts.values.map { abs($0) }.max() ?? 0 }
    }

    static let spacing: CGFloat = 28

    static func nearest(to baseline: CGFloat) -> CGFloat {
        (baseline / spacing).rounded() * spacing
    }

    static func areas(in paper: CGRect, outside printed: CGRect) -> [CGRect] {
        let print = paper.intersection(printed)
        guard !print.isNull, !print.isEmpty else { return [paper] }
        return [
            CGRect(x: paper.minX, y: paper.minY, width: paper.width, height: print.minY - paper.minY),
            CGRect(x: paper.minX, y: print.minY, width: print.minX - paper.minX, height: print.height),
            CGRect(x: print.maxX, y: print.minY, width: paper.maxX - print.maxX, height: print.height),
            CGRect(x: paper.minX, y: print.maxY, width: paper.width, height: paper.maxY - print.maxY),
        ].filter { !$0.isEmpty }
    }

    static func shouldApply(_ alignment: Alignment) -> Bool {
        abs(alignment.offset) >= 0.5 || abs(alignment.angle) >= 0.005 || alignment.largestShift >= 0.5
    }

    /// The line that the line at `index` belongs to. `nil` for a highlighter,
    /// a drawing, or too little ink to tell a baseline.
    static func alignment(in strokes: [PKStroke], around index: Int) -> Alignment? {
        guard strokes.indices.contains(index), strokes[index].ink.inkType != .marker else { return nil }
        let usable = eligible(strokes, indices: nil)
        guard usable.contains(index) else { return nil }
        let letter = letterHeight(of: usable.map { strokes[$0].renderBounds })
        let reach = max(letter * 3, spacing * 2)
        let focus = strokes[index].renderBounds.midY
        let near = usable.filter { abs(strokes[$0].renderBounds.midY - focus) <= reach }
        let found = groups(in: near, strokes: strokes, letter: letter)
        guard let group = found.first(where: { $0.contains(index) }) else { return nil }
        var used: [Int: CGFloat] = [:]
        return alignment(for: group, strokes: strokes, letter: letter, used: &used)
    }

    /// Every line in the chosen ink, from top to bottom. Lines already on a
    /// guide are still straightened and their letters aligned.
    static func alignments(in strokes: [PKStroke], indices: [Int]) -> [Alignment] {
        let usable = eligible(strokes, indices: indices)
        guard !usable.isEmpty else { return [] }
        let letter = letterHeight(of: usable.map { strokes[$0].renderBounds })
        var found = groups(in: usable, strokes: strokes, letter: letter)
        found.sort { a, b in
            let ya = median(a.map { strokes[$0].renderBounds.midY }) ?? 0
            let yb = median(b.map { strokes[$0].renderBounds.midY }) ?? 0
            return ya < yb
        }
        var used: [Int: CGFloat] = [:]
        return found.compactMap { alignment(for: $0, strokes: strokes, letter: letter, used: &used) }
    }

    /// The strokes as they are after the alignment.
    static func applying(_ alignment: Alignment, to strokes: [PKStroke]) -> [PKStroke] {
        var result = strokes
        for index in alignment.indices where result.indices.contains(index) {
            result[index] = result[index].moved(by: alignment.movement(for: index))
        }
        return result
    }

    /// Whether every moved stroke stays on the paper.
    static func fits(_ alignment: Alignment, in strokes: [PKStroke], paper: CGRect) -> Bool {
        let inside = paper.insetBy(dx: -0.5, dy: -0.5)
        return alignment.indices.allSatisfy { index in
            guard strokes.indices.contains(index) else { return true }
            return inside.contains(strokes[index].moved(by: alignment.movement(for: index)).renderBounds)
        }
    }

    // MARK: The strokes of a line

    /// A usual letter height that a single giant shape cannot pull up.
    private static func letterHeight(of boxes: [CGRect]) -> CGFloat {
        let usual = InkLines.letterHeight(of: boxes)
        let heights = boxes.map(\.height).sorted()
        guard let middle = median(heights) else { return usual }
        let likely = heights.filter { $0 >= middle * 0.25 && $0 <= middle * 2.5 }
        let typical = median(likely) ?? middle
        let height = typical < 6 ? usual : min(usual, typical)
        return max(height, boxes.map(\.width).max().map { $0 / 40 } ?? 1, 1)
    }

    private static func eligible(_ strokes: [PKStroke], indices: [Int]?) -> [Int] {
        let chosen = indices.map(Set.init) ?? Set(strokes.indices)
        let usable = chosen.sorted().filter { number in
            guard strokes.indices.contains(number), strokes[number].ink.inkType != .marker else { return false }
            return !strokes[number].renderBounds.isEmpty
        }
        guard !usable.isEmpty else { return [] }
        let letter = letterHeight(of: usable.map { strokes[$0].renderBounds })
        let tallest = max(letter * 3.5, 120), widest = max(letter * 7, 140)
        return usable.filter { number in
            let rect = strokes[number].renderBounds
            return rect.height <= tallest && rect.width <= widest
        }
    }

    private static func groups(in list: [Int], strokes: [PKStroke], letter: CGFloat) -> [[Int]] {
        guard !list.isEmpty else { return [] }
        let boxes = list.map { strokes[$0].renderBounds }
        let tinyLimit = max(letter * 0.32, 3)
        let big = boxes.indices.filter { boxes[$0].height >= tinyLimit }
        let tiny = boxes.indices.filter { boxes[$0].height < tinyLimit }
        var parent = Array(boxes.indices)
        func root(_ number: Int) -> Int {
            var number = number
            while parent[number] != number {
                parent[number] = parent[parent[number]]
                number = parent[number]
            }
            return number
        }
        func join(_ a: Int, _ b: Int) { parent[root(a)] = root(b) }

        let order = big.sorted { boxes[$0].minX < boxes[$1].minX }
        let near = letter * 2.5, lineGap = letter * 3
        for (position, a) in order.enumerated() where position + 1 < order.count {
            let boxA = boxes[a]
            for b in order[(position + 1)...] {
                let boxB = boxes[b]
                if boxB.minX - boxA.maxX > lineGap { break }
                if sameLine(boxA, boxB, letter: letter, near: near, gap: lineGap) { join(a, b) }
            }
        }
        // A dot or a bar follows its nearest letter. It never joins two lines.
        for small in tiny {
            let box = boxes[small]
            var best: (distance: CGFloat, index: Int)?
            for other in big {
                let otherBox = boxes[other]
                let across = max(max(box.minX - otherBox.maxX, otherBox.minX - box.maxX), 0)
                let down = max(max(box.minY - otherBox.maxY, otherBox.minY - box.maxY), 0)
                guard across <= letter * 0.7, down <= letter * 0.8 else { continue }
                let distance = across * across + down * down
                if best == nil || distance < best!.distance { best = (distance, other) }
            }
            if let best { join(small, best.index) }
        }
        var found: [Int: [Int]] = [:]
        for position in boxes.indices { found[root(position), default: []].append(list[position]) }
        return found.values.map { $0.sorted() }
    }

    private static func sameLine(_ a: CGRect, _ b: CGRect, letter: CGFloat, near: CGFloat, gap: CGFloat) -> Bool {
        let aside = max(a.minX, b.minX) - min(a.maxX, b.maxX)
        let apart = max(a.minY, b.minY) - min(a.maxY, b.maxY)
        let smaller = min(a.height, b.height)
        guard apart < 0 else { return false }
        let common = -apart
        if aside <= near, common >= smaller * 0.35, common > 0 { return true }
        return aside <= gap && common > smaller * 0.5 && common > letter * 0.25
    }

    /// The strokes of one letter. H's two sides and its bar move as one, and
    /// so do the stem and dot of an "i".
    private struct Glyph {
        var box: CGRect
        var indices: [Int]
    }

    private static func glyphs(in group: [Int], strokes: [PKStroke], letter: CGFloat) -> [Glyph] {
        let boxes = group.map { strokes[$0].renderBounds }
        var parent = Array(boxes.indices)
        func root(_ number: Int) -> Int {
            var number = number
            while parent[number] != number {
                parent[number] = parent[parent[number]]
                number = parent[number]
            }
            return number
        }
        func join(_ a: Int, _ b: Int) { parent[root(a)] = root(b) }

        let tiny = max(letter * 0.32, 3)
        for a in boxes.indices {
            for b in boxes.indices where b > a {
                if sameGlyph(boxes[a], boxes[b], letter: letter, tiny: tiny) { join(a, b) }
            }
        }
        var parts: [Int: [Int]] = [:]
        for position in boxes.indices { parts[root(position), default: []].append(position) }
        return parts.values.map { part in
            let first = boxes[part[0]]
            let box = part.dropFirst().reduce(first) { $0.union(boxes[$1]) }
            return Glyph(box: box, indices: part.map { group[$0] }.sorted())
        }.sorted { $0.box.minX < $1.box.minX }
    }

    private static func sameGlyph(_ a: CGRect, _ b: CGRect, letter: CGFloat, tiny: CGFloat) -> Bool {
        let across = max(a.minX - b.maxX, b.minX - a.maxX)
        let down = max(a.minY - b.maxY, b.minY - a.maxY)
        if a.height < tiny || b.height < tiny {
            return across <= letter * 0.25 && down <= letter * 0.45
        }
        if across < 0, down < 0 { return true }
        let shared = min(a.width, b.width)
        let overlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        return down <= letter * 0.08 && shared > 0 && overlap >= shared * 0.5
    }

    // MARK: One line

    private struct Sample {
        var x: CGFloat
        var y: CGFloat
    }

    private struct LineFit {
        var slope: CGFloat
        var intercept: CGFloat
        var inliers: [Int]
    }

    private static func alignment(
        for group: [Int], strokes: [PKStroke], letter: CGFloat, used: inout [Int: CGFloat]
    ) -> Alignment? {
        let boxes = group.map { strokes[$0].renderBounds }
        let strongLimit = max(letter * 0.35, 5)
        let strong = boxes.indices.filter { boxes[$0].height >= strongLimit }
        guard strong.count >= 2 else { return nil }
        let points = strong.map { Sample(x: boxes[$0].midX, y: boxes[$0].maxY) }
        let fit = fitLine(points, letter: letter, rotateSpan: max(spacing * 1.5, letter * 1.5))
        let centerX = median(fit.inliers.map { points[$0].x }) ?? points[0].x
        let baseline = fit.slope * centerX + fit.intercept

        let nearestGuide = nearest(to: baseline)
        var target = nearestGuide
        var grid = Int((nearestGuide / spacing).rounded())
        let sameRow = max(letter * 0.5, 5)
        if let row = used[grid], abs(row - baseline) > sameRow {
            // Two lines that both fall around one guide keep their distance:
            // the later one goes to the near guide that is still free. Two
            // pieces of the same row share their guide.
            let around = [grid - 1, grid + 1].filter { number in
                used[number].map { abs($0 - baseline) <= sameRow } ?? true
            }
            guard let best = around.min(by: { abs(CGFloat($0) * spacing - baseline) < abs(CGFloat($1) * spacing - baseline) }),
                  abs(CGFloat(best) * spacing - baseline) <= spacing * 0.75 else { return nil }
            grid = best
            target = CGFloat(best) * spacing
        }
        used[grid] = used[grid].map { ($0 + baseline) / 2 } ?? baseline

        let offset = target - baseline
        let angle = -atan(fit.slope)
        let cosine = cos(angle), sine = sin(angle)
        let transform = CGAffineTransform(
            a: cosine, b: sine, c: -sine, d: cosine,
            tx: centerX - cosine * centerX + sine * baseline,
            ty: baseline - sine * centerX - cosine * baseline + offset
        )

        // A glyph on the line moves as one piece, so a letter keeps its shape.
        // A descender sits too far below to be a shaken letter and stays low.
        let below = tolerance(for: letter), above = max(letter * 0.35, below)
        let found = glyphs(in: group, strokes: strokes, letter: letter)
        var shifts: [Int: CGFloat] = [:]
        var anchors: [(glyph: Glyph, shift: CGFloat)] = []
        var satellites: [Glyph] = []
        for glyph in found {
            let residual = residual(of: glyph, in: strokes, fit: fit)
            if glyph.box.height >= strongLimit {
                // A descender sits below the line, so a low glyph is only
                // shaken by a little. A letter clearly above the line comes
                // down again.
                let shift = residual <= below && residual >= -above ? -residual * cosine : 0
                anchors.append((glyph, shift))
                guard abs(shift) >= 0.01 else { continue }
                for index in glyph.indices { shifts[index] = shift }
            } else {
                satellites.append(glyph)
            }
        }
        // A detached dot or comma follows the letter beside it.
        for glyph in satellites {
            var best: (distance: CGFloat, shift: CGFloat)?
            for anchor in anchors {
                let box = anchor.glyph.box
                let across = max(max(glyph.box.minX - box.maxX, box.minX - glyph.box.maxX), 0)
                let down = max(max(glyph.box.minY - box.maxY, box.minY - glyph.box.maxY), 0)
                guard across <= letter * 1.2, down <= letter * 1.2 else { continue }
                let distance = across * across + down * down
                if best == nil || distance < best!.distance { best = (distance, anchor.shift) }
            }
            guard let best, abs(best.shift) >= 0.01 else { continue }
            for index in glyph.indices { shifts[index] = best.shift }
        }
        return Alignment(indices: group.sorted(), transform: transform, offset: offset, angle: angle, shifts: shifts)
    }

    /// A line through the bottoms of the letters that ignores descenders.
    private static func fitLine(_ points: [Sample], letter: CGFloat, rotateSpan: CGFloat) -> LineFit {
        guard let first = points.first else { return LineFit(slope: 0, intercept: 0, inliers: []) }
        guard points.count > 1 else { return LineFit(slope: 0, intercept: first.y, inliers: [0]) }
        let tolerance = tolerance(for: letter), maxSlope = tan(0.35)
        let ys = points.map(\.y).sorted()
        func quantile(_ share: CGFloat) -> CGFloat {
            let index = min(max(Int(CGFloat(ys.count - 1) * share), 0), ys.count - 1)
            return ys[index]
        }
        var lines: [(slope: CGFloat, intercept: CGFloat)] = [(0, quantile(0.5)), (0, quantile(0.3))]
        let ordered = points.indices.sorted { points[$0].x < points[$1].x }
        let sampled: [Int]
        if points.count <= 48 {
            sampled = ordered
        } else {
            let step = max(1, ordered.count / 40)
            sampled = stride(from: 0, to: ordered.count, by: step).map { ordered[$0] }
        }
        for (position, a) in sampled.enumerated() where position + 1 < sampled.count {
            let one = points[a]
            for b in sampled[(position + 1)...] {
                let dx = points[b].x - one.x
                guard abs(dx) >= max(letter * 0.25, 3) else { continue }
                let slope = (points[b].y - one.y) / dx
                guard abs(slope) <= maxSlope else { continue }
                lines.append((slope, one.y - slope * one.x))
            }
        }
        var found: [(score: (Int, CGFloat, CGFloat), slope: CGFloat, intercept: CGFloat, inliers: [Int])] = []
        for line in lines {
            var inliers: [Int] = []
            for (number, point) in points.enumerated()
            where abs(point.y - (line.slope * point.x + line.intercept)) <= tolerance {
                inliers.append(number)
            }
            let score = (inliers.count, -abs(line.slope), -line.intercept)
            found.append((score, line.slope, line.intercept, inliers))
        }
        guard let lead = found.max(by: { $0.score < $1.score }) else {
            return LineFit(slope: 0, intercept: first.y, inliers: [0])
        }
        // Two descenders can outnumber one letter on the line. When a parallel
        // line clearly above has almost as much ink, it is the baseline.
        let leadCenter = median(lead.inliers.map { points[$0].x }) ?? first.x
        let above = found.filter { line in
            let separation = (lead.slope - line.slope) * leadCenter + lead.intercept - line.intercept
            return line.inliers.count >= lead.inliers.count - 1
                && abs(line.slope - lead.slope) <= 0.05
                && separation > tolerance
        }.min { $0.intercept < $1.intercept }
        let best = above ?? lead
        let inlierPoints = best.inliers.map { points[$0] }
        let xs = inlierPoints.map(\.x)
        let span = (xs.max() ?? 0) - (xs.min() ?? 0)
        let rise = (inlierPoints.map(\.y).max() ?? 0) - (inlierPoints.map(\.y).min() ?? 0)
        var slope: CGFloat = 0, intercept: CGFloat
        if inlierPoints.count >= 3, span >= rotateSpan, rise > tolerance {
            let ordered = inlierPoints.sorted { $0.x < $1.x }
            let kept: [Sample]
            if ordered.count <= 64 {
                kept = ordered
            } else {
                let step = max(1, ordered.count / 64)
                kept = stride(from: 0, to: ordered.count, by: step).map { ordered[$0] }
            }
            var slopes: [CGFloat] = []
            for (position, one) in kept.enumerated() where position + 1 < kept.count {
                for other in kept[(position + 1)...] {
                    let dx = other.x - one.x
                    if abs(dx) >= max(letter * 0.35, 4) {
                        slopes.append((other.y - one.y) / dx)
                    }
                }
            }
            if let found = median(slopes) { slope = min(max(found, -maxSlope), maxSlope) }
            intercept = median(inlierPoints.map { $0.y - slope * $0.x }) ?? first.y
        } else {
            let bottoms = inlierPoints.map(\.y).sorted()
            // With only two marks, a far lower one is kept below as a descender.
            if bottoms.count == 2, bottoms[1] - bottoms[0] > tolerance {
                intercept = bottoms[0]
            } else {
                intercept = bottoms[bottoms.count / 2]
            }
        }
        return LineFit(slope: slope, intercept: intercept, inliers: best.inliers)
    }

    /// How far a shaken letter may sit below its baseline. A descender sits
    /// farther down, so it is not lifted onto the line.
    private static func tolerance(for letter: CGFloat) -> CGFloat { max(letter * 0.12, 2.2) }

    /// How far the bottom of a glyph lies below the fitted line, in the
    /// filling of the line. Follows the true points when the line turned.
    private static func residual(of glyph: Glyph, in strokes: [PKStroke], fit: LineFit) -> CGFloat {
        guard abs(fit.slope) > 0.0001 else { return glyph.box.maxY - fit.intercept }
        var deepest: CGFloat?
        for index in glyph.indices where strokes.indices.contains(index) {
            let stroke = strokes[index], way = stroke.transform
            for point in stroke.path {
                let place = point.location.applying(way)
                // How far the ink around this point reaches down the line.
                let reach = abs(point.size.height / 2 * (way.d - fit.slope * way.c))
                    + abs(point.size.width / 2 * (way.b - fit.slope * way.a))
                let value = place.y - fit.slope * place.x + reach - fit.intercept
                if let current = deepest {
                    if value > current { deepest = value }
                } else {
                    deepest = value
                }
            }
        }
        return deepest ?? glyph.box.maxY - (fit.slope * glyph.box.midX + fit.intercept)
    }

    private static func median(_ values: [CGFloat]) -> CGFloat? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
