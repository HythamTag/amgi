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
            // Close, similarly sized letters laid out side by side can
            // share a steep baseline. Letters above one another cannot.
            let sideBySide = aside >= 0 && aside <= letter * 0.6
            let similarSize = max(a.height, b.height) <= smaller * 1.15
            if sideBySide, similarSize, common >= smaller * 0.35 { return true }

            let lower = a.maxY > b.maxY ? a : b, upper = a.maxY > b.maxY ? b : a
            guard lower.height > upper.height * 1.15, lower.minY >= upper.minY - max(letter * 0.12, 2) else { return false }
        }
        if aside <= near, common >= smaller * 0.35, common > 0 { return true }
        return aside <= gap && common > smaller * 0.5 && common > letter * 0.25
    }

    /// The strokes of one letter. H's two sides and its bar move as one when
    /// they overlap, and a dot or bar follows its letter without joining two
    /// letters together.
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
        let tinyMarks = boxes.indices.filter { isTinyMark(boxes[$0], letter: letter, tiny: tiny) }
        let big = boxes.indices.filter { boxes[$0].height >= tiny }
        // Normal strokes that overlap to make one letter, such as the two
        // strokes of an X, move together.
        for (position, a) in big.enumerated() where position + 1 < big.count {
            let boxA = boxes[a]
            for b in big[(position + 1)...] {
                let boxB = boxes[b]
                let overlapX = min(boxA.maxX, boxB.maxX) - max(boxA.minX, boxB.minX)
                let overlapY = min(boxA.maxY, boxB.maxY) - max(boxA.minY, boxB.minY)
                let shared = min(boxA.width, boxB.width), sharedY = min(boxA.height, boxB.height)
                let overlaps = overlapX > 0 && overlapY > 0 && shared > 0 && sharedY > 0
                    && overlapX >= shared * 0.3 && overlapY >= sharedY * 0.25
                let gapY = max(boxA.minY - boxB.maxY, boxB.minY - boxA.maxY)
                let meets = shared > 0 && overlapX >= shared * 0.3 && gapY >= 0 && gapY <= letter * 0.2
                if overlaps || meets { join(a, b) }
            }
        }
        // A dot or bar belongs to one nearest letter. It never joins two
        // letters, so a crossbar that reaches the next letter cannot pull it in.
        for mark in tinyMarks {
            let box = boxes[mark]
            var best: (fraction: CGFloat, distance: CGFloat, index: Int)?
            for other in big {
                let otherBox = boxes[other]
                let overlap = min(box.maxX, otherBox.maxX) - max(box.minX, otherBox.minX)
                guard overlap >= 0 else { continue }
                let down = max(box.minY - otherBox.maxY, otherBox.minY - box.maxY)
                guard down <= letter * 0.45 else { continue }
                let fraction = min(overlap / max(min(box.width, otherBox.width), 1e-6), 1)
                let distance = abs(box.midX - otherBox.midX)
                let better = best.map { current -> Bool in
                    if abs(fraction - current.fraction) > 0.001 { return fraction > current.fraction }
                    if abs(distance - current.distance) > 0.01 { return distance < current.distance }
                    return other < current.index
                } ?? true
                if better { best = (fraction, distance, other) }
            }
            if let best { join(mark, best.index) }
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
        let finalTolerance = max(letter * 0.15, 2.5)
        let bottoms = strong.map { baselineBottom(of: $0, strokes: strokes, letter: letter) }

        // The line that most letters rest on. It follows a slant, so a line
        // written uphill or downhill is still understood.
        let points = strong.indices.map { Sample(x: strong[$0].box.midX, y: bottoms[$0]) }
        let fit = fitLine(points, letter: letter, finalTolerance: finalTolerance)
        func baseline(at x: CGFloat) -> CGFloat { fit.slope * x + fit.intercept }
        func residual(_ index: Int) -> CGFloat {
            bottoms[index] - baseline(at: strong[index].box.midX)
        }
        let topNear = max(letter * 0.35, finalTolerance)
        let topSlack = max(letter * 0.12, 1.5)
        let topElevations = strong.indices.map { baseline(at: strong[$0].box.midX) - strong[$0].box.minY }

        // A letter below the line is a descender when its top reaches as high
        // as a shorter letter's top. A tall letter merely written low has its
        // top higher than the short letters, so it is no descender.
        var candidates = strong.indices.filter { residual($0) > finalTolerance }
        var anchors = strong.indices.filter { !candidates.contains($0) }
        if anchors.isEmpty {
            anchors = Array(strong.indices)
            candidates = []
        }
        var descenders = Set<Int>()
        if !candidates.isEmpty {
            let tallest = anchors.map { strong[$0].box.height }.max() ?? 0
            let medianTop = median(anchors.map { topElevations[$0] }) ?? 0
            for index in candidates {
                let box = strong[index].box
                let top = topElevations[index]
                let hangsFromShorter = anchors.contains { other in
                    let peer = strong[other].box
                    return abs(top - topElevations[other]) <= topNear
                        && top <= topElevations[other] + topSlack
                        && box.height > peer.height * 1.12
                }
                var hangs = hangsFromShorter
                if !hangs, tallest > 0 {
                    if box.height > tallest * 1.1, top <= medianTop - max(letter * 0.08, 1.5) {
                        hangs = true
                    } else if box.height >= tallest * 0.72, box.height <= tallest * 0.95,
                              medianTop - top >= tallest * 0.3 {
                        hangs = true
                    }
                }
                if hangs { descenders.insert(index) }
            }
        }
        var anchorsNow = strong.indices.filter { !descenders.contains($0) }
        if anchorsNow.isEmpty {
            anchorsNow = Array(strong.indices)
            descenders.removeAll()
        }
        anchors = anchorsNow
        let baselineMiddle = median(anchors.map { bottoms[$0] }) ?? bottoms[0]

        // A line keeps its own height. When someone is still writing on it,
        // the letters already there say where its baseline is.
        var target = baselineMiddle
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

        var strongShifts: [CGFloat] = []
        strongShifts.reserveCapacity(strong.count)
        for index in strong.indices {
            if descenders.contains(index) {
                // A tail goes with the line, so it keeps its depth below it.
                strongShifts.append(target - baseline(at: strong[index].box.midX))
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
        return Alignment(indices: moving, offset: target - baselineMiddle, tilt: atan(fit.slope), shifts: shifts)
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

    /// A line through the bottoms of the letters. The search uses a narrow
    /// band so a slanted line cannot thread through both the baseline and the
    /// tails below it. The accepted line is fitted again on the letters found.
    private static func fitLine(_ points: [Sample], letter: CGFloat, finalTolerance: CGFloat) -> LineFit {
        guard let first = points.first else { return LineFit(slope: 0, intercept: 0, inliers: []) }
        guard points.count > 1 else { return LineFit(slope: 0, intercept: first.y, inliers: [0]) }
        let maxSlope = tan(0.35)
        let ys = points.map(\.y).sorted()
        if points.count == 2 {
            // Two marks alone cannot show a slant. If they are far apart in
            // height, the higher one is the baseline and the other a tail.
            if ys[1] - ys[0] > finalTolerance { return LineFit(slope: 0, intercept: ys[0], inliers: [0]) }
            return LineFit(slope: 0, intercept: (ys[0] + ys[1]) / 2, inliers: [0, 1])
        }
        let searchTolerance = max(letter * 0.07, 1.4)
        func quantile(_ share: CGFloat) -> CGFloat {
            let index = min(max(Int(CGFloat(ys.count - 1) * share), 0), ys.count - 1)
            return ys[index]
        }
        var lines: [(slope: CGFloat, intercept: CGFloat)] = [
            (0, quantile(0.5)), (0, quantile(0.3)), (0, ys[0]), (0, ys[ys.count - 1]),
        ]
        let ordered = points.indices.sorted { points[$0].x < points[$1].x }
        let sampled: [Int]
        if points.count <= 48 {
            sampled = ordered
        } else {
            let step = max(1, ordered.count / 40)
            sampled = Array(stride(from: 0, to: ordered.count, by: step).prefix(40).map { ordered[$0] })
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
            where abs(point.y - (line.slope * point.x + line.intercept)) <= searchTolerance {
                inliers.append(number)
            }
            found.append((score: (inliers.count, -abs(line.slope), -line.intercept),
                          slope: line.slope, intercept: line.intercept, inliers: inliers))
        }
        guard let lead = found.max(by: { $0.score < $1.score }) else {
            return LineFit(slope: 0, intercept: first.y, inliers: [0])
        }
        // Two descenders can outnumber one letter on the line. When a parallel
        // line above has almost as much ink, it is the baseline.
        let leadCenter = median(lead.inliers.map { points[$0].x }) ?? first.x
        let aboveLimit = max(letter * 1.5, searchTolerance * 3)
        let above = found.compactMap { line -> (score: (Int, CGFloat, CGFloat), slope: CGFloat, intercept: CGFloat, inliers: [Int])? in
            let separation = (lead.slope - line.slope) * leadCenter + lead.intercept - line.intercept
            guard line.inliers.count >= lead.inliers.count - 1, abs(line.slope - lead.slope) <= 0.05,
                  separation > searchTolerance, separation <= aboveLimit else { return nil }
            return (score: (line.inliers.count, -separation, -abs(line.slope)),
                    slope: line.slope, intercept: line.intercept, inliers: line.inliers)
        }.max(by: { $0.score < $1.score })
        let best = above ?? lead
        let inlierPoints = best.inliers.map { points[$0] }
        let xs = inlierPoints.map(\.x)
        let span = (xs.max() ?? 0) - (xs.min() ?? 0)
        var slope: CGFloat = 0, intercept: CGFloat
        if inlierPoints.count >= 3, span >= max(letter * 0.8, 8) {
            var slopes: [CGFloat] = []
            for (position, one) in inlierPoints.enumerated() where position + 1 < inlierPoints.count {
                for other in inlierPoints[(position + 1)...] {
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
        } else if inlierPoints.count == 2, span >= max(letter * 1.2, 12) {
            let one = inlierPoints[0], other = inlierPoints[1]
            let dx = other.x - one.x
            slope = abs(dx) > 1e-6 ? min(max((other.y - one.y) / dx, -maxSlope), maxSlope) : 0
            intercept = median(inlierPoints.map { $0.y - slope * $0.x }) ?? first.y
        } else {
            intercept = median(inlierPoints.map(\.y)) ?? first.y
        }
        return LineFit(slope: slope, intercept: intercept, inliers: best.inliers)
    }

    private static func median(_ values: [CGFloat]) -> CGFloat? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
