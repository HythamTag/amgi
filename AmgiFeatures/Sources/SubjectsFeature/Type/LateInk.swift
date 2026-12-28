//
//  LateInk.swift
//  SubjectsFeature
//

import CoreGraphics
import Handwriting
import PencilKit

/// Something small that someone adds to words or a formula when those are type
/// already, such as a square or the dot of an i.
enum LateInk {
    /// The type is never quite as large as the ink was. So the new lines go to
    /// the same place in the ink, and all of it can be read as one.
    /// - Parameters:
    ///   - old: the ink that became the type.
    ///   - type: where the type is now, in the coordinates of the new lines.
    static func joined(_ new: [PKStroke], to old: PKDrawing, shownIn type: CGRect) -> [PKStroke]? {
        let ink = InkStroke.strokes(of: old.strokes).bounds, late = InkStroke.strokes(of: new).bounds
        guard ink.width > 0, ink.height > 0, type.width > 0, type.height > 0, !new.isEmpty else { return nil }
        let scale = ink.height / type.height
        let place = CGPoint(x: ink.minX + (late.midX - type.minX) * ink.width / type.width, y: ink.minY + (late.midY - type.minY) * scale)
        let move = CGAffineTransform(translationX: -late.midX, y: -late.midY)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: place.x, y: place.y))
        return old.strokes + PKDrawing(strokes: new).transformed(using: move).strokes
    }

    /// Small, and in the type or close to it. Whoever goes on beside it writes
    /// something larger, or further away.
    static func isLate(_ ink: CGRect, for type: CGRect, size: CGFloat) -> Bool {
        ink.width < max(type.width * 0.5, size * 1.5) && ink.height < max(type.height * 0.75, size)
            && type.insetBy(dx: -size * 0.8, dy: -size * 0.8).contains(CGPoint(x: ink.midX, y: ink.midY))
    }
}
