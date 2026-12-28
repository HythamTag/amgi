//
//  PenCut.swift
//  Handwriting
//

package import CoreGraphics
package import Foundation
package import PencilKit

/// A pencil can lose the glass for a moment in the middle of a fast line, such
/// as with a worn or loose tip. For the iPad that is the end of one line and
/// the beginning of the next.
package enum PenCut {
    /// Nobody lifts a pen and puts it down again as fast as this.
    static let pause: TimeInterval = 0.045
    /// As far as a fast pen comes in that time, on the screen.
    static let way: CGFloat = 80

    /// Whether a line only goes on.
    package static func goesOn(from end: CGPoint, at ended: TimeInterval, to start: CGPoint, at began: TimeInterval, scale: CGFloat = 1) -> Bool {
        let pause = began - ended
        return pause > -0.012 && pause < Self.pause && hypot(start.x - end.x, start.y - end.y) * scale < way
    }

    /// The lines one after the other, with all pieces of one line together.
    /// - Parameter scale: points on the screen for one on the paper.
    package static func lines(_ strokes: [PKStroke], scale: CGFloat) -> [[PKStroke]] {
        var lines: [[PKStroke]] = []
        for stroke in strokes {
            if let last = lines.last?.last, isOne(last, stroke, scale: scale) { lines[lines.count - 1].append(stroke) } else { lines.append([stroke]) }
        }
        return lines
    }

    private static func isOne(_ a: PKStroke, _ b: PKStroke, scale: CGFloat) -> Bool {
        guard a.ink.inkType == b.ink.inkType, a.ink.color == b.ink.color, a.mask == nil, b.mask == nil,
              let end = a.path.last, let start = b.path.first else { return false }
        return goesOn(
            from: end.location.applying(a.transform), at: a.path.creationDate.timeIntervalSinceReferenceDate + end.timeOffset,
            to: start.location.applying(b.transform), at: b.path.creationDate.timeIntervalSinceReferenceDate, scale: scale
        )
    }
}

extension PKStroke {
    /// One line of its pieces.
    static func joined(_ pieces: [PKStroke]) -> PKStroke {
        let first = pieces[0], back = first.transform.inverted()
        guard pieces.count > 1 else { return first }
        /// A pen gets thin where it is lifted, and here it was not.
        let ends = 3
        var points: [PKStrokePoint] = []
        for piece in pieces {
            let late = piece.path.creationDate.timeIntervalSince(first.path.creationDate)
            var own = piece.path.map { $0.moved(by: piece.transform.concatenating(back), later: late) }
            if points.count > ends, own.count > ends {
                let before = points[points.count - 1 - ends], after = own[ends], steps = CGFloat(2 * ends + 1)
                for number in 0..<ends {
                    let place = points.count - ends + number
                    points[place] = points[place].as(wide: before, after, at: CGFloat(number + 1) / steps)
                    own[number] = own[number].as(wide: before, after, at: CGFloat(ends + number + 1) / steps)
                }
            }
            points += own
        }
        return PKStroke(ink: first.ink, path: PKStrokePath(controlPoints: points, creationDate: first.path.creationDate), transform: first.transform)
    }
}

private extension PKStrokePoint {
    func moved(by move: CGAffineTransform, later: TimeInterval) -> PKStrokePoint {
        PKStrokePoint(
            location: location.applying(move), timeOffset: timeOffset + later, size: size, opacity: opacity, force: force, azimuth: azimuth, altitude: altitude
        )
    }

    /// As wide as a line is between two of its points.
    func `as`(wide before: PKStrokePoint, _ after: PKStrokePoint, at part: CGFloat) -> PKStrokePoint {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        return PKStrokePoint(
            location: location, timeOffset: timeOffset,
            size: CGSize(width: between(before.size.width, after.size.width), height: between(before.size.height, after.size.height)),
            opacity: between(before.opacity, after.opacity), force: between(before.force, after.force), azimuth: azimuth, altitude: altitude
        )
    }
}
