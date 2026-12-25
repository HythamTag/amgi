//
//  InkPicture.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// The writing as a reader sees it: black lines of one width on white, whatever
/// pen and colour were used.
package struct InkPicture: Equatable, Sendable {
    package let width: Int
    package let height: Int
    /// 0 is black and 1 is white, row by row.
    package private(set) var pixels: [Float]

    /// The square that a formula reader was made for.
    struct Square: Sendable {
        var side: Int
        /// What is around the writing in the pictures the reader learned from.
        var around: Float
        /// Otherwise the writing is in the upper left corner.
        var isCentred: Bool
    }

    /// As large as fits into the square of a formula reader.
    static func square(_ strokes: [InkStroke], line: CGFloat, for square: Square) -> InkPicture {
        let area = strokes.bounds, side = square.side, room = CGFloat(side)
        let scale = (room - line) / max(area.width, area.height, 1)
        let size = CGSize(width: area.width * scale + line, height: area.height * scale + line)
        let origin = square.isCentred
            ? CGPoint(x: ((room - size.width) / 2).rounded(.down), y: ((room - size.height) / 2).rounded(.down)) : .zero
        var picture = InkPicture(width: side, height: side, filled: square.around)
        picture.fill(CGRect(origin: origin, size: size))
        picture.draw(strokes, line: line, scale: scale, move: CGPoint(
            x: origin.x + line / 2 - area.minX * scale, y: origin.y + line / 2 - area.minY * scale
        ))
        return picture
    }

    /// A line of words with white paper around it. The letters are about
    /// `letter` pixels tall.
    package static func strip(_ strokes: [InkStroke], letter: CGFloat = 48, widest: CGFloat = 3000) -> InkPicture {
        let area = strokes.bounds, scale = scale(of: strokes, letter: letter, widest: widest), margin = letter * margin
        var picture = InkPicture(
            width: max(Int(area.width * scale + 2 * margin), 1), height: max(Int(area.height * scale + 2 * margin), 1), filled: 1
        )
        picture.draw(strokes, line: max(letter / 12, 2), scale: scale, move: CGPoint(x: margin - area.minX * scale, y: margin - area.minY * scale))
        return picture
    }

    /// The white paper around it, by the size of a letter.
    private static let margin: CGFloat = 0.8

    private static func scale(of strokes: [InkStroke], letter: CGFloat, widest: CGFloat) -> CGFloat {
        let area = strokes.bounds
        return min(letter / InkLines.letterHeight(of: strokes.map(\.bounds)), widest / max(area.width, 1), widest / max(area.height, 1))
    }

    /// Where a part of the picture of `strip` is on the paper.
    /// - Parameter part: from 0 to 1, from the upper left corner.
    func place(of part: CGRect, for strokes: [InkStroke], letter: CGFloat = 48, widest: CGFloat = 3000) -> CGRect {
        let area = strokes.bounds, scale = Self.scale(of: strokes, letter: letter, widest: widest), margin = letter * Self.margin
        return CGRect(
            x: (part.minX * CGFloat(width) - margin) / scale + area.minX, y: (part.minY * CGFloat(height) - margin) / scale + area.minY,
            width: part.width * CGFloat(width) / scale, height: part.height * CGFloat(height) / scale
        )
    }

    private init(width: Int, height: Int, filled: Float) {
        self.width = width
        self.height = height
        pixels = Array(repeating: filled, count: width * height)
    }

    private mutating func fill(_ rect: CGRect) {
        for y in max(Int(rect.minY), 0)..<min(Int(rect.maxY.rounded(.up)), height) {
            for x in max(Int(rect.minX), 0)..<min(Int(rect.maxX.rounded(.up)), width) { pixels[y * width + x] = 1 }
        }
    }

    private mutating func draw(_ strokes: [InkStroke], line: CGFloat, scale: CGFloat, move: CGPoint) {
        for stroke in strokes {
            let points = stroke.points.map { CGPoint(x: $0.x * scale + move.x, y: $0.y * scale + move.y) }
            var last = points[0]
            draw(from: last, to: last, line: line)
            for point in points.dropFirst() where hypot(point.x - last.x, point.y - last.y) > 0.3 {
                draw(from: last, to: point, line: line)
                last = point
            }
        }
    }

    /// Darkens every pixel by how near it is to the piece of the line.
    private mutating func draw(from a: CGPoint, to b: CGPoint, line: CGFloat) {
        let reach = line / 2 + 0.5
        let rows = max(Int(min(a.y, b.y) - reach), 0)...min(max(Int(max(a.y, b.y) + reach), 0), height - 1)
        let columns = max(Int(min(a.x, b.x) - reach), 0)...min(max(Int(max(a.x, b.x) + reach), 0), width - 1)
        let way = CGPoint(x: b.x - a.x, y: b.y - a.y), length = way.x * way.x + way.y * way.y
        for y in rows {
            for x in columns {
                let from = CGPoint(x: CGFloat(x) + 0.5 - a.x, y: CGFloat(y) + 0.5 - a.y)
                let part = length > 0 ? min(max((from.x * way.x + from.y * way.y) / length, 0), 1) : 0
                let distance = hypot(from.x - part * way.x, from.y - part * way.y)
                let light = Float(1 - min(max(reach - distance, 0), 1))
                if light < pixels[y * width + x] { pixels[y * width + x] = light }
            }
        }
    }
}
