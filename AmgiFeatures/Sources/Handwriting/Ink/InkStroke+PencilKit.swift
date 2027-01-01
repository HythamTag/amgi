//
//  InkStroke+PencilKit.swift
//  Handwriting
//

import CoreGraphics
import Foundation
package import PencilKit

package extension InkStroke {
    /// What is left of a line after rubbing out parts of it. A highlighter
    /// writes nothing.
    static func strokes(of stroke: PKStroke) -> [InkStroke] {
        stroke.ink.inkType == .marker ? [] : stroke.visibleInk()
    }

    static func strokes(of strokes: [PKStroke]) -> [InkStroke] { strokes.flatMap { Self.strokes(of: $0) } }
}

extension PKStroke {
    /// Keep erased gaps and the stroke's current transform in both hit testing and highlighting.
    package func visibleInk(step: CGFloat = 2) -> [InkStroke] {
        guard !path.isEmpty else { return [] }
        return maskedPathRanges.compactMap { range in
            var points = path.interpolatedPoints(in: range, by: .distance(step)).map(\.location)
            points.append(path.interpolatedLocation(at: range.upperBound))
            return InkStroke(points: points.map { $0.applying(transform) })
        }
    }

    /// Tells the lines of one page apart. Two pieces of one line have the same
    /// date, but not the same place.
    package struct Mark: Hashable, Sendable {
        var date: Date
        var x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat
        var points: Int

        /// Ink that went over a canvas can be a hair off.
        package static func == (a: Mark, b: Mark) -> Bool {
            a.date == b.date && a.points == b.points && [a.x - b.x, a.y - b.y, a.width - b.width, a.height - b.height].allSatisfy { $0.magnitude < 0.1 }
        }

        package func hash(into hasher: inout Hasher) {
            hasher.combine(date)
            hasher.combine(points)
        }
    }

    /// The same line at another place.
    package func moved(by move: CGAffineTransform) -> PKStroke {
        var new = self
        new.transform = transform.concatenating(move)
        return new
    }

    package var mark: Mark {
        Mark(date: path.creationDate, x: renderBounds.minX, y: renderBounds.minY, width: renderBounds.width, height: renderBounds.height, points: path.count)
    }
}
