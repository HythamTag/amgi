//
//  WritingGuide.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import PencilKit

/// Aligns the letters of a line with its baseline, the way Samsung Notes does:
/// every letter stays upright and moves up or down to the same line. Descenders
/// stay below it, and dots or bars follow the letter they belong to. A line is
/// levelled where it is, not pushed to a fixed page grid.
enum WritingGuide {
    /// What one line of writing does. Each stroke only moves straight up or
    /// down, so no letter is turned or reshaped.
    struct Alignment {
        /// The strokes that move.
        var indices: [Int]
        /// How far the line's own baseline moved, for callers that show it.
        var offset: CGFloat
        /// The angle of the line before it was levelled, in radians.
        var tilt: CGFloat
        /// The vertical move of each stroke in `indices`.
        var shifts: [Int: CGFloat]

        func movement(for index: Int) -> CGAffineTransform {
            guard let shift = shifts[index], abs(shift) > 0.0001 else { return .identity }
            return CGAffineTransform(translationX: 0, y: shift)
        }

        var largestShift: CGFloat { shifts.values.map { abs($0) }.max() ?? 0 }
    }

    static let spacing: CGFloat = 28

    /// The grid line nearest to a height. Smart Guideline shows its guides
    /// here; aligning letters keeps each line at its own baseline instead.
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
        alignment.largestShift >= 0.5
    }

    /// The line that the stroke at `index` belongs to. `nil` for a highlighter,
    /// a drawing, or too little ink to tell a baseline.
    ///
    /// - Parameter new: In automatic mode, the strokes that were just written.
    ///   Only they move, and the strokes already on the line show the baseline
    ///   they should join. When `nil`, the whole line moves.
    static func alignment(in strokes: [PKStroke], around index: Int, adjusting new: Set<Int>? = nil) -> Alignment? {
        guard strokes.indices.contains(index), strokes[index].ink.inkType != .marker else { return nil }
        let usable = eligible(strokes, indices: nil)
        guard usable.contains(index) else { return nil }
        let letter = letterHeight(of: usable.map { strokes[$0].renderBounds })
        let reach = max(letter * 3, spacing * 2)
        let focus = strokes[index].renderBounds.midY
        let near = usable.filter { abs(strokes[$0].renderBounds.midY - focus) <= reach }
        let found = groups(in: near, strokes: strokes, letter: letter)
        guard let group = found.first(where: { $0.contains(index) }) else { return nil }
        let movable = new.map { Set(group).intersection($0) } ?? Set(group)
        guard movable.contains(index) else { return nil }
        let context = Set(group).subtracting(movable)
        return alignment(for: group, strokes: strokes, letter: letter, movable: movable, context: context)
    }

    /// Every line in the chosen ink, from top to bottom. Lines already level are
    /// still checked so that a stray letter can join them.
    static func alignments(in strokes: [PKStroke], indices: [Int]) -> [Alignment] {
        let usable = eligible(strokes, indices: indices)
        guard !usable.isEmpty else { return [] }
        let letter = letterHeight(of: usable.map { strokes[$0].renderBounds })
        let found = groups(in: usable, strokes: strokes, letter: letter)
        return found
            .sorted { a, b in
                let ya = median(a.map { strokes[$0].renderBounds.midY }) ?? 0
                let yb = median(b.map { strokes[$0].renderBounds.midY }) ?? 0
                return ya < yb
            }
            .compactMap { group in
                let movable = Set(group)
                return alignment(for: group, strokes: strokes, letter: letter, movable: movable, context: [])
            }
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
        let tallest = max(letter * 3.5, 110), widest = max(letter * 25, 700)
        return usable.filter { number in
            let rect = strokes[number].renderBounds
            guard rect.height <= tallest, rect.width <= widest else { return false }
            // A long flat rule is no piece of writing.
            return rect.width <= max(rect.height * 80, 400)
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
        let near = letter * 2.5, lineGap = letter * 6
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
                guard across <= letter * 1.0, down <= letter * 0.9 else { continue }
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
        // Two lines close together can touch through a long descender and the
        // next line's tall letters. A letter hangs from its own line, so its
        // bottom is near the bottoms beside it.
        let bottomGap = abs(a.maxY - b.maxY)
        if bottomGap > min(letter * 0.65, spacing * 0.58) {
            let lower = a.maxY > b.maxY ? a : b, upper = a.maxY > b.maxY ? b : a
            guard lower.height > upper.height * 1.15, lower.minY >= upper.minY - tolerance(for: letter) else { return false }
        }
        if aside <= near, common >= smaller * 0.35, common > 0 { return true }
        return aside <= gap && common > smaller * 0.5 && common > letter * 0.25
    }

    /// The strokes of one letter. H's two sides and its bar move as one, and
    /// so do the stem and dot of an "i", or a loop and the tail below it.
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

    /// A dot, bar or compact mark that may belong to the letter beside it.
    private static func isTinyMark(_ box: CGRect, letter: CGFloat, tiny: CGFloat) -> Bool {
        box.height < tiny && box.width <= max(letter * 1.1, 8)
    }

    private static func sameGlyph(_ a: CGRect, _ b: CGRect, letter: CGFloat, tiny: CGFloat) -> Bool {
        let aTiny = isTinyMark(a, letter: letter, tiny: tiny)
        let bTiny = isTinyMark(b, letter: letter, tiny: tiny)
        let across = max(a.minX - b.maxX, b.minX - a.maxX)
        let down = max(a.minY - b.maxY, b.minY - a.maxY)
        if aTiny && bTiny { return false }
        if aTiny || bTiny {
            // A long flat rule is no dot or bar of a letter.
            if (a.height < tiny && !aTiny) || (b.height < tiny && !bTiny) { return false }
            // A dot or bar belongs to a letter it sits over, never across a gap
            // to the next letter.
            return across <= 0 && down <= letter * 0.45
        }
        if a.height < tiny || b.height < tiny { return false }
        let overlapX = min(a.maxX, b.maxX) - max(a.minX, b.minX)
        let overlapY = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        let shared = min(a.width, b.width), sharedY = min(a.height, b.height)
        if overlapX > 0, overlapY > 0, shared > 0, sharedY > 0,
           overlapX >= shared * 0.3, overlapY >= sharedY * 0.25 { return true }
        // Two parts of one letter can also meet end to end, as a loop and the
        // tail of a "g" written in two strokes.
        let gapY = max(a.minY - b.maxY, b.minY - a.maxY)
        return shared > 0 && overlapX >= shared * 0.3 && gapY >= 0 && gapY <= letter * 0.2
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
        for group: [Int], strokes: [PKStroke], letter: CGFloat, movable: Set<Int>, context: Set<Int>
    ) -> Alignment? {
        let found = glyphs(in: group, strokes: strokes, letter: letter)
        let strongLimit = max(letter * 0.35, 5)
        let strong = found.filter { $0.box.height >= strongLimit }
        guard !strong.isEmpty else { return nil }
        let tolerance = tolerance(for: letter)
        let topNear = max(letter * 0.35, tolerance)
        let bottoms = strong.map { baselineBottom(of: $0, strokes: strokes, letter: letter) }

        /// A letter that starts level with a shorter one and hangs below it
        /// has a tail below the line.
        func hangs(_ box: CGRect, below peer: CGRect) -> Bool {
            let starts = box.minY >= peer.minY - tolerance && box.minY - peer.minY <= topNear
            return starts && box.height > peer.height * 1.3 && box.maxY > peer.maxY + tolerance
        }

        // Descenders that obviously hang from a shorter letter do not take
        // part in the baseline fit.
        var descenders = Set<Int>()
        for index in strong.indices {
            if strong.indices.contains(where: { number in
                number != index && hangs(strong[index].box, below: strong[number].box)
            }) {
                descenders.insert(index)
            }
        }
        var fitIndices = strong.indices.filter { !descenders.contains($0) }
        if fitIndices.isEmpty {
            fitIndices = Array(strong.indices)
            descenders.removeAll()
        }

        let points = fitIndices.map { Sample(x: strong[$0].box.midX, y: bottoms[$0]) }
        let fit = fitLine(points, letter: letter)
        func residual(_ index: Int) -> CGFloat {
            bottoms[index] - (fit.slope * strong[index].box.midX + fit.intercept)
        }
        var candidates = fitIndices.filter { residual($0) > tolerance }
        var anchors = fitIndices.filter { !candidates.contains($0) }
        if anchors.isEmpty {
            anchors = fitIndices
            candidates = []
        }
        // The fit can still be fooled by two descenders. Check the shape of a
        // low letter before deciding it hangs below the line.
        if !candidates.isEmpty {
            let heights = anchors.map { strong[$0].box.height }
            let tallest = heights.max() ?? 0
            let medianTop = median(anchors.map { strong[$0].box.minY }) ?? strong[candidates[0]].box.minY
            for index in candidates {
                let box = strong[index].box
                if anchors.contains(where: { hangs(box, below: strong[$0].box) }) {
                    descenders.insert(index)
                    continue
                }
                guard tallest > 0 else { continue }
                let topDrop = box.minY - medianTop
                let hangsByShape = box.height > tallest * 1.1 && box.minY >= medianTop + max(letter * 0.08, 1.5)
                let shortEnough = box.height >= tallest * 0.72 && box.height <= tallest * 1.05 && topDrop >= tallest * 0.3
                if hangsByShape {
                    descenders.insert(index)
                } else if shortEnough {
                    if box.height <= tallest * 0.95 {
                        descenders.insert(index)
                    } else {
                        let paired = candidates.contains { other in
                            other != index && abs(bottoms[other] - bottoms[index]) <= tolerance
                        }
                        if paired { descenders.insert(index) }
                    }
                }
            }
        }
        var anchorsNow = strong.indices.filter { !descenders.contains($0) }
        if anchorsNow.isEmpty {
            anchorsNow = Array(strong.indices)
            descenders.removeAll()
        }
        anchors = anchorsNow
        let baseline = median(anchors.map { bottoms[$0] }) ?? bottoms[0]

        // A line keeps its own height. When someone is still writing on it,
        // the letters already there say where its baseline is.
        var target = baseline
        if !context.isEmpty {
            var contextBottoms: [CGFloat] = []
            for index in anchors {
                let glyph = strong[index]
                let own = glyph.indices.filter { context.contains($0) }
                guard !own.isEmpty else { continue }
                if own.count == glyph.indices.count {
                    contextBottoms.append(bottoms[index])
                    continue
                }
                // Only a letter of the old line shows a baseline. A dot that
                // was there already says nothing about where the line sits.
                let boxes = own.map { strokes[$0].renderBounds }
                let box = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
                if box.height >= strongLimit { contextBottoms.append(box.maxY) }
            }
            if let found = median(contextBottoms) { target = found }
        }

        // Where the letters beside a descender move, and how that move trends
        // across the line, so a tail follows its line when it slants.
        let anchorShifts = anchors
            .map { (x: strong[$0].box.midX, shift: target - bottoms[$0]) }
            .sorted { $0.x < $1.x }
        var trend: CGFloat = 0
        if anchorShifts.count >= 2 {
            let count = CGFloat(anchorShifts.count)
            let meanX = anchorShifts.reduce(0) { $0 + $1.x } / count
            let meanShift = anchorShifts.reduce(0) { $0 + $1.shift } / count
            let denominator = anchorShifts.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) }
            if denominator > 1e-6 {
                let slope = anchorShifts.reduce(0) { $0 + ($1.x - meanX) * ($1.shift - meanShift) } / denominator
                trend = min(max(slope, -tan(0.35)), tan(0.35))
            }
        }
        func shiftAt(_ x: CGFloat) -> CGFloat {
            guard let first = anchorShifts.first, let last = anchorShifts.last else { return 0 }
            if x < first.x {
                let delta = min(max(trend * (x - first.x), -letter * 0.9), letter * 0.9)
                return first.shift + delta
            }
            if x > last.x {
                let delta = min(max(trend * (x - last.x), -letter * 0.9), letter * 0.9)
                return last.shift + delta
            }
            for position in 0..<max(anchorShifts.count - 1, 0) {
                let a = anchorShifts[position], b = anchorShifts[position + 1]
                if x >= a.x, x <= b.x {
                    let width = b.x - a.x
                    if width < 1e-6 { return (a.shift + b.shift) / 2 }
                    let share = (x - a.x) / width
                    return a.shift + (b.shift - a.shift) * share
                }
            }
            return last.shift
        }
        var strongShifts: [CGFloat] = []
        strongShifts.reserveCapacity(strong.count)
        for index in strong.indices {
            if descenders.contains(index) {
                strongShifts.append(shiftAt(strong[index].box.midX))
            } else {
                strongShifts.append(target - bottoms[index])
            }
        }
        var allShifts: [Int: CGFloat] = [:]
        for index in strong.indices {
            for stroke in strong[index].indices { allShifts[stroke] = strongShifts[index] }
        }
        // A loose dot, comma or bar follows the nearest letter.
        for glyph in found where glyph.box.height < strongLimit {
            var best: (distance: CGFloat, index: Int)?
            for (index, other) in strong.enumerated() {
                let across = max(max(glyph.box.minX - other.box.maxX, other.box.minX - glyph.box.maxX), 0)
                let down = max(max(glyph.box.minY - other.box.maxY, other.box.minY - glyph.box.maxY), 0)
                guard across <= letter * 1.2, down <= letter * 1.2 else { continue }
                let distance = across * across + down * down
                if best == nil || distance < best!.distance { best = (distance, index) }
            }
            let shift = best.map { strongShifts[$0.index] } ?? 0
            for stroke in glyph.indices { allShifts[stroke] = shift }
        }
        let moving = group.filter { movable.contains($0) }.sorted()
        guard !moving.isEmpty else { return nil }
        var shifts: [Int: CGFloat] = [:]
        for index in moving { shifts[index] = allShifts[index] ?? 0 }
        return Alignment(indices: moving, offset: target - baseline, tilt: atan(fit.slope), shifts: shifts)
    }

    /// Where a letter rests on the line. Most letters rest at the bottom of
    /// their box. A long word written in one stroke may end in a tail; its
    /// baseline is where most columns along it end, not the end of the tail.
    private static func baselineBottom(of glyph: Glyph, strokes: [PKStroke], letter: CGFloat) -> CGFloat {
        guard glyph.box.width > max(letter * 2.5, 20) else { return glyph.box.maxY }
        let columnWidth = max(letter * 0.35, 2)
        var columns: [Int: CGFloat] = [:]
        for index in glyph.indices where strokes.indices.contains(index) {
            let stroke = strokes[index], way = stroke.transform
            for point in stroke.path {
                let place = point.location.applying(way)
                let radius = abs(point.size.height / 2 * way.d) + abs(point.size.width / 2 * way.b)
                let column = Int(((place.x - glyph.box.minX) / columnWidth).rounded(.down))
                let bottom = place.y + radius
                if bottom > (columns[column] ?? -CGFloat.greatestFiniteMagnitude) { columns[column] = bottom }
            }
        }
        return median(Array(columns.values)) ?? glyph.box.maxY
    }

    /// A line through the bottoms of the letters. It keeps descenders and
    /// stray marks from tipping the line, and prefers a level line unless a
    /// slant clearly fits more letters. Aligning letters does not turn them;
    /// the slant only helps tell a descender from a letter written low.
    private static func fitLine(_ points: [Sample], letter: CGFloat) -> LineFit {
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
            var picks: [Int] = []
            for position in 0..<40 {
                let pick = ordered[position * (ordered.count - 1) / 39]
                if picks.last != pick { picks.append(pick) }
            }
            sampled = picks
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
        // A slant has to explain clearly more letters than a level line does.
        let slantCost: CGFloat = 12
        var found: [(score: (CGFloat, CGFloat, CGFloat), slope: CGFloat, intercept: CGFloat, inliers: [Int])] = []
        for line in lines {
            var inliers: [Int] = []
            for (number, point) in points.enumerated()
            where abs(point.y - (line.slope * point.x + line.intercept)) <= tolerance {
                inliers.append(number)
            }
            found.append((score: (CGFloat(inliers.count) - abs(line.slope) * slantCost, -abs(line.slope), -line.intercept),
                          slope: line.slope, intercept: line.intercept, inliers: inliers))
        }
        guard let lead = found.max(by: { $0.score < $1.score }) else {
            return LineFit(slope: 0, intercept: first.y, inliers: [0])
        }
        // Two descenders can outnumber one letter on the line. When a parallel
        // line above has almost as much ink, it is the baseline.
        let leadCenter = median(lead.inliers.map { points[$0].x }) ?? first.x
        let aboveLimit = max(letter * 1.5, tolerance * 3)
        let above = found.compactMap { line -> (score: (CGFloat, CGFloat, CGFloat), slope: CGFloat, intercept: CGFloat, inliers: [Int])? in
            let separation = (lead.slope - line.slope) * leadCenter + lead.intercept - line.intercept
            guard line.inliers.count >= lead.inliers.count - 1, abs(line.slope - lead.slope) <= 0.05,
                  separation > tolerance, separation <= aboveLimit else { return nil }
            return (score: (CGFloat(line.inliers.count) - abs(line.slope) * slantCost, -separation, -abs(line.slope)),
                    slope: line.slope, intercept: line.intercept, inliers: line.inliers)
        }.max(by: { $0.score < $1.score })
        let best = above ?? lead
        let inlierPoints = best.inliers.map { points[$0] }
        let xs = inlierPoints.map(\.x)
        let span = (xs.max() ?? 0) - (xs.min() ?? 0)
        let rise = (inlierPoints.map(\.y).max() ?? 0) - (inlierPoints.map(\.y).min() ?? 0)
        var slope: CGFloat = 0, intercept: CGFloat
        let rotateSpan = max(spacing * 1.5, letter * 1.5)
        if inlierPoints.count >= 3, span >= rotateSpan, rise > tolerance {
            let orderedPoints = inlierPoints.sorted { $0.x < $1.x }
            let kept: [Sample]
            if orderedPoints.count <= 64 {
                kept = orderedPoints
            } else {
                let step = max(1, orderedPoints.count / 64)
                kept = stride(from: 0, to: orderedPoints.count, by: step).map { orderedPoints[$0] }
            }
            var slopes: [CGFloat] = []
            for (position, one) in kept.enumerated() where position + 1 < kept.count {
                for other in kept[(position + 1)...] {
                    let dx = other.x - one.x
                    if abs(dx) >= max(letter * 0.35, 4) { slopes.append((other.y - one.y) / dx) }
                }
            }
            if let foundSlope = median(slopes) {
                slope = min(max(foundSlope, -maxSlope), maxSlope)
                intercept = median(inlierPoints.map { $0.y - slope * $0.x }) ?? first.y
            } else {
                intercept = median(inlierPoints.map(\.y)) ?? first.y
            }
        } else {
            let bottoms = inlierPoints.map(\.y).sorted()
            // With only two marks, a far lower one is kept below as a descender.
            if bottoms.count == 2, let higher = bottoms.first, let lower = bottoms.last, lower - higher > tolerance {
                intercept = higher
            } else {
                intercept = median(bottoms) ?? first.y
            }
        }
        return LineFit(slope: slope, intercept: intercept, inliers: best.inliers)
    }

    /// How far a shaken letter may sit from the line. A descender sits farther
    /// down, so it is not lifted onto the line.
    private static func tolerance(for letter: CGFloat) -> CGFloat { max(letter * 0.12, 2.2) }

    private static func median(_ values: [CGFloat]) -> CGFloat? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
