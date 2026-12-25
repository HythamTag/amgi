//
//  InkStroke+PencilKit.swift
//  Handwriting
//

import CoreGraphics
package import PencilKit

package extension InkStroke {
    /// What is left of a line after rubbing out parts of it. A highlighter
    /// writes nothing.
    static func strokes(of stroke: PKStroke) -> [InkStroke] {
        guard stroke.ink.inkType != .marker, !stroke.path.isEmpty else { return [] }
        return stroke.maskedPathRanges.compactMap { range in
            var points = stroke.path.interpolatedPoints(in: range, by: .distance(2)).map(\.location)
            // The steps can end before the end of the line.
            points.append(stroke.path.interpolatedLocation(at: range.upperBound))
            return InkStroke(points: points.map { $0.applying(stroke.transform) })
        }
    }

    static func strokes(of strokes: [PKStroke]) -> [InkStroke] { strokes.flatMap { Self.strokes(of: $0) } }
}
