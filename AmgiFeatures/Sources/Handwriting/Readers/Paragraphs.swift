//
//  Paragraphs.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// Where a new line begins, and where the old one only had no more room.
/// Writing by hand has no return key, but people leave signs of it.
package enum Paragraphs {
    package enum Start: Equatable, Sendable {
        case line, bullet, number
        /// The same paragraph as the row above.
        case goesOn
    }

    package struct Row: Sendable {
        /// `nil` for a row that is only a formula.
        var text: String?
        var strokes: [CGRect]

        package init(text: String?, strokes: [CGRect]) {
            self.text = text
            self.strokes = strokes
        }

        fileprivate var rect: CGRect { Paragraphs.around(strokes) }
    }

    /// How a row begins, and how many of its letters are only the sign of a
    /// list.
    package struct Beginning: Equatable, Sendable {
        package var start: Start
        package var sign = 0

        package init(_ start: Start, sign: Int = 0) {
            self.start = start
            self.sign = sign
        }
    }

    /// - Parameter room: from where to where someone could write, such as the
    ///   sides of a box. `nil` where nobody knows.
    package static func beginnings(of rows: [Row], room: ClosedRange<CGFloat>? = nil) -> [Beginning] {
        guard !rows.isEmpty else { return [] }
        let letter = InkLines.letterHeight(of: rows.flatMap(\.strokes)), rects = rows.map(\.rect)
        let widest = rects.map(\.maxX).max() ?? 0
        let end = room.map { max($0.upperBound - letter * 0.8, widest) } ?? widest
        let start = min(room?.lowerBound ?? .infinity, rects.map(\.minX).min() ?? 0)
        var all: [Beginning] = [], left = rects[0].minX, textLeft = left
        for (number, row) in rows.enumerated() {
            let rect = rects[number]
            guard let text = row.text else {
                all.append(Beginning(.line))
                (left, textLeft) = (rect.minX, rect.minX)
                continue
            }
            if let list = list(text, row.strokes, letter: letter) {
                all.append(list.beginning)
                (left, textLeft) = (rect.minX, list.textLeft)
                continue
            }
            if number > 0, let before = rows[number - 1].text, goesOn(
                text, rect, after: before, rects[number - 1], [left, textLeft], letter: letter, end: end, wide: end - start, isKnown: room != nil
            ) {
                all.append(Beginning(.goesOn))
            } else {
                all.append(Beginning(.line))
                (left, textLeft) = (rect.minX, rect.minX)
            }
        }
        return all
    }

    // swiftlint:disable:next function_parameter_count
    private static func goesOn(
        _ text: String, _ rect: CGRect, after before: String, _ above: CGRect, _ lefts: [CGFloat], letter: CGFloat, end: CGFloat, wide: CGFloat,
        isKnown: Bool
    ) -> Bool {
        let last = before.last { !$0.isWhitespace }
        guard rect.minY - above.maxY < letter * 1.7, last != ":", lefts.contains(where: { abs($0 - rect.minX) < letter * 1.8 }) else { return false }
        if last == "-", text.first?.isLowercase == true { return true }
        // Would the first word have had room in the row above?
        let words = text.split(separator: " "), share = CGFloat(words.first?.count ?? 0) / CGFloat(max(text.count, 1))
        let isFull = above.maxX + letter * 0.6 + rect.width * share > end
        let startsSmall = text.first?.isLowercase == true || last == ","
        // Where the edge is not known, the longest row says little alone.
        if isFull { return isKnown || startsSmall }
        return startsSmall && end - above.maxX < wide * 0.35 && last != "."
    }

    // MARK: Lists

    private static func list(_ text: String, _ strokes: [CGRect], letter: CGFloat) -> (beginning: Beginning, textLeft: CGFloat)? {
        let row = strokes.sorted { $0.minX < $1.minX }, whole = around(row)
        guard let first = row.first else { return nil }
        let next = row.dropFirst().first { $0.minX > first.maxX }?.minX ?? first.maxX
        if let sign = text.firstMatch(of: /^[\-–—•·*●]\s*(?=\S)/) {
            return (Beginning(.bullet, sign: sign.output.count), next)
        }
        if let sign = text.firstMatch(of: /^\(?\d{1,2}[.)]\s*(?=\p{L})/) {
            return (Beginning(.number, sign: sign.output.count), first.minX + letter * 1.5)
        }
        // The reader of words can miss a dash or a dot in front of them.
        guard row.count > 2, next - first.maxX > letter * 0.3, abs(first.midY - whole.midY) < letter * 0.6 else { return nil }
        let isDash = first.height < letter * 0.3 && first.width > letter * 0.3 && first.width < letter * 1.8
        let isDot = max(first.width, first.height) < letter * 0.45
        return isDash || isDot ? (Beginning(.bullet), next) : nil
    }

    fileprivate static func around(_ strokes: [CGRect]) -> CGRect {
        guard let first = strokes.first else { return .zero }
        // A straight line has an empty rectangle, and `union` would forget it.
        var left = first.minX, top = first.minY, right = first.maxX, bottom = first.maxY
        for stroke in strokes {
            (left, top) = (min(left, stroke.minX), min(top, stroke.minY))
            (right, bottom) = (max(right, stroke.maxX), max(bottom, stroke.maxY))
        }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
