//
//  InkPick.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// Hit-test the actual pen path before grouping words and formulas.
package enum InkPick {
    /// One outline or four successive sides, in drawing order.
    private struct Frame {
        let indices: Range<Int>
        let bounds: CGRect

        static func find(in strokes: [InkStroke]) -> [Self] {
            var result: [Self] = []
            var index = 0
            while index < strokes.count {
                let one = strokes[index], rect = one.bounds
                if one.isFrame {
                    result.append(Frame(indices: index..<(index + 1), bounds: rect))
                } else if index + 4 <= strokes.count, one.canBeSide {
                    let group = index..<(index + 4)
                    let sides = strokes[group]
                    if sides.allSatisfy(\.canBeSide),
                       let bounds = DrawnBox.rect(of: sides.map(\.points), scale: 1, care: .normal) {
                        result.append(Frame(indices: group, bounds: bounds))
                        index += 4
                        continue
                    }
                }
                index += 1
            }
            return result.sorted { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
        }
    }

    /// The border is one selection. Its contents stay individually editable.
    package static func piece(at point: CGPoint, in strokes: [InkStroke], reach: CGFloat) -> (indices: [Int], isFrame: Bool) {
        let frames = Frame.find(in: strokes)
        func enclosing(_ point: CGPoint) -> Range<Int>? {
            frames.first { $0.bounds.contains(point) }?.indices
        }
        let container = enclosing(point)
        guard let first = nearest(to: point, in: strokes, reach: reach, indices: strokes.indices) else {
            return (container.map(Array.init) ?? [], container != nil)
        }
        let sides = Set(frames.flatMap(\.indices))
        // Let the border win a near tie where it crosses a letter.
        if let border = sides.contains(first) ? first : nearest(to: point, in: strokes, reach: reach * 0.3, indices: sides),
           let frame = frames.first(where: { $0.indices.contains(border) }) {
            return (Array(frame.indices), true)
        }
        let candidates = strokes.indices.filter { index in
            if index == first { return true }
            guard !sides.contains(index) else { return false }
            let rect = strokes[index].bounds
            return enclosing(CGPoint(x: rect.midX, y: rect.midY)) == container
        }
        return (writing(around: first, in: strokes, candidates: candidates), false)
    }

    private static func writing(around first: Int, in strokes: [InkStroke], candidates: [Int]) -> [Int] {
        let own = strokes[first].bounds, around = around(first, in: strokes, candidates: candidates)
        let letter = InkLines.letterHeight(of: around.map { strokes[$0].bounds })
        // A loop, a frame or a long arrow is one thing, and never a part of the
        // words in it.
        func isDrawing(_ rect: CGRect) -> Bool { min(rect.width, rect.height) > letter * 3.2 || rect.height > letter * 6 }
        guard !isDrawing(own) else { return [first] }
        let near = candidates.filter { number in
            let rect = strokes[number].bounds
            return rect.minX < own.maxX + letter * 40 && rect.maxX > own.minX - letter * 40 && rect.minY < own.maxY + letter * 5
                && rect.maxY > own.minY - letter * 5 && !isDrawing(rect)
        }
        let rows = InkLines.numbers(near.map { strokes[$0] }, gap: Self.gap).map { $0.map { near[$0] } }
        guard let row = rows.first(where: { $0.contains(first) }) else { return [first] }
        // The whole row knows better than the signs beside the finger.
        let height = InkLines.letterHeight(of: row.map { strokes[$0].bounds })
        if isFormula(row.map { strokes[$0].bounds }, letter: height) { return row + limits(of: row, rows, strokes, letter: height) }
        return words(of: row, strokes, letter: height).first { $0.contains(first) } ?? row
    }

    /// More room than this many letters is between two columns, and never in
    /// one formula.
    private static let gap: CGFloat = 4

    // MARK: Which stroke

    private static func nearest(to point: CGPoint, in strokes: [InkStroke], reach: CGFloat, indices: some Sequence<Int>) -> Int? {
        var best: (number: Int, distance: CGFloat)?
        for number in indices {
            let stroke = strokes[number]
            let rect = stroke.bounds, limit = best?.distance ?? reach
            guard point.x >= rect.minX - limit, point.x <= rect.maxX + limit, point.y >= rect.minY - limit, point.y <= rect.maxY + limit else { continue }
            let distance = stroke.distance(to: point)
            if distance <= limit { best = (number, distance) }
        }
        return best?.number
    }

    /// Those that tell how large the letters are here.
    private static func around(_ first: Int, in strokes: [InkStroke], candidates: [Int]) -> [Int] {
        let own = strokes[first].bounds, side = max(own.width, own.height, 24) * 6
        let area = own.insetBy(dx: -side, dy: -side / 3)
        return candidates.filter { $0 == first || (area.minX < strokes[$0].bounds.midX && area.maxX > strokes[$0].bounds.midX && area.minY < strokes[$0].bounds.midY && area.maxY > strokes[$0].bounds.midY) }
    }

    // MARK: Words

    private static func words(of row: [Int], _ strokes: [InkStroke], letter: CGFloat) -> [[Int]] {
        var joined: [[Int]] = [], waits = false
        for piece in pieces(row, strokes.map(\.bounds), letter: letter) {
            // A dash, a dot or a single letter alone says nothing.
            let rects = piece.map { strokes[$0].bounds }, isSmall = isFlat(rects, letter: letter) || (rects.count <= 2 && rects.width < letter * 1.1)
            if let last = joined.last, waits || isSmall, let left = last.map({ strokes[$0].bounds.maxX }).max(), let right = rects.map(\.minX).min(),
               right - left < letter * 2 {
                joined[joined.count - 1] = last + piece
            } else {
                joined.append(piece)
            }
            waits = isSmall
        }
        return joined
    }

    /// From left to right, with room between them.
    private static func pieces(_ row: [Int], _ rects: [CGRect], letter: CGFloat) -> [[Int]] {
        var pieces: [[Int]] = [], end = -CGFloat.infinity
        for number in row.sorted(by: { rects[$0].minX < rects[$1].minX }) {
            if rects[number].minX - end > letter * 0.62 { pieces.append([]) }
            pieces[pieces.count - 1].append(number)
            end = max(end, rects[number].maxX)
        }
        return pieces
    }

    // MARK: Formulas

    /// "=" and "+" between its signs, or something above and below another
    /// sign, as in a fraction or a sum.
    static func isFormula(_ row: [CGRect], letter: CGFloat) -> Bool {
        guard row.count > 2 else { return false }
        if pieces(Array(row.indices), row, letter: letter * 0.4).contains(where: { isPlus($0.map { row[$0] }, letter: letter) }) { return true }
        return row.indices.contains { number in
            let sign = row[number], others = row.indices.filter { $0 != number }.map { row[$0] }
            return isEqual(sign, others, letter: letter) || isBetween(sign, others, letter: letter)
        }
    }

    /// Small signs far below a sum are a row of their own for a reader.
    private static func limits(of row: [Int], _ rows: [[Int]], _ strokes: [InkStroke], letter: CGFloat) -> [Int] {
        let own = row.map { strokes[$0] }.bounds
        return rows.filter { other in
            let rect = other.map { strokes[$0] }.bounds
            return other != row && rect.width < letter * 4 && rect.height < letter * 1.3 && rect.minX > own.minX && rect.maxX < own.maxX
                && max(rect.minY - own.maxY, own.minY - rect.maxY) < letter * 0.8
        }.flatMap(\.self)
    }

    private static func isFlat(_ rects: [CGRect], letter: CGFloat) -> Bool { rects.allSatisfy { $0.height < letter * 0.45 } }

    /// Two short lines, one above the other, and nothing beside them that they
    /// could be a part of.
    private static func isEqual(_ line: CGRect, _ others: [CGRect], letter: CGFloat) -> Bool {
        func isLine(_ rect: CGRect) -> Bool { rect.height < min(letter * 0.4, rect.width * 0.7) && rect.width > letter * 0.25 && rect.width < letter * 2 }
        guard isLine(line) else { return false }
        return others.contains { other in
            let apart = other.minY - line.maxY, common = min(line.maxX, other.maxX) - max(line.minX, other.minX)
            guard isLine(other), apart > 0, apart < letter * 0.8, common > min(line.width, other.width) * 0.5 else { return false }
            let both = line.union(other)
            return !others.contains { third in
                guard third != other, third.maxY > both.minY, third.minY < both.maxY else { return false }
                // The bars of an "E" only touch its long line.
                let isTall = third.width < third.height * 0.5 && third.minY <= both.minY + letter * 0.1 && third.maxY >= both.maxY - letter * 0.1
                let near = isTall ? letter * 0.15 : 0
                return third.maxX + near > both.minX && third.minX - near < both.maxX
            }
        }
    }

    /// A line across another one, alone. A "t" has its word around it.
    private static func isPlus(_ rects: [CGRect], letter: CGFloat) -> Bool {
        guard rects.count == 2, rects.width < letter * 1.4, rects.width > letter * 0.25 else { return false }
        let (flat, tall) = rects[0].height < rects[1].height ? (rects[0], rects[1]) : (rects[1], rects[0])
        return flat.height < flat.width * 0.5 && tall.width < tall.height * 0.5 && tall.midX > flat.minX + flat.width * 0.2 && tall.midX < flat.maxX - flat.width * 0.2
            && flat.midY > tall.minY + tall.height * 0.2 && flat.midY < tall.maxY - tall.height * 0.2
    }

    private static func isBetween(_ sign: CGRect, _ others: [CGRect], letter: CGFloat) -> Bool {
        guard sign.width > letter * 0.5 else { return false }
        let near = others.filter { $0.midX > sign.minX && $0.midX < sign.maxX && $0.height > letter * 0.3 }
        return near.contains { $0.maxY <= sign.minY + letter * 0.1 } && near.contains { $0.minY >= sign.maxY - letter * 0.1 }
    }
}

private extension [CGRect] {
    var width: CGFloat { (map(\.maxX).max() ?? 0) - (map(\.minX).min() ?? 0) }
}

extension InkStroke {
    /// Normalizing the sides keeps a shallow frame from looking like a line
    /// or an ellipse to the shape recognizer. Short loops are usually letters.
    fileprivate var isFrame: Bool {
        guard points.count >= 5, max(bounds.width, bounds.height) >= 48, min(bounds.width, bounds.height) >= 8,
              let start = points.first, let end = points.last,
              hypot((start.x - end.x) / bounds.width, (start.y - end.y) / bounds.height) < 0.25
        else { return false }
        let square = points.map {
            CGPoint(x: 100 * ($0.x - bounds.minX) / bounds.width, y: 100 * ($0.y - bounds.minY) / bounds.height)
        }
        guard case .closed(let corners) = CleanShape(square) else { return false }
        return corners.count == 4
    }

    fileprivate var canBeSide: Bool {
        let length = max(bounds.width, bounds.height)
        return length >= 20 && min(bounds.width, bounds.height) < length * 0.2
    }

    func distance(to point: CGPoint) -> CGFloat {
        guard points.count > 1 else { return points.first.map { hypot($0.x - point.x, $0.y - point.y) } ?? .infinity }
        return zip(points, points.dropFirst()).reduce(.infinity) {
            min($0, Self.distance(point, from: $1.0, to: $1.1))
        }
    }
}
