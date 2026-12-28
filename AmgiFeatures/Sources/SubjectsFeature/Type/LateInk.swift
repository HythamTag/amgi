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

    /// The same for what goes on behind a line. The new lines keep their size:
    /// people write them as large as the ones before.
    static func joined(_ new: [PKStroke], behind old: PKDrawing, shownIn type: CGRect) -> [PKStroke]? {
        let ink = InkStroke.strokes(of: old.strokes).bounds, late = InkStroke.strokes(of: new).bounds
        guard ink.width > 0, ink.height > 0, !new.isEmpty else { return nil }
        let gap = min(max(late.minX - type.maxX, 6), InkLines.letterHeight(of: InkStroke.strokes(of: new).map(\.bounds)) * 0.8 + 6)
        let move = CGAffineTransform(translationX: ink.maxX + gap - late.minX, y: ink.midY - type.midY)
        return old.strokes + PKDrawing(strokes: new).transformed(using: move).strokes
    }

    /// In the same line as the type, and soon behind it.
    static func goesOn(_ ink: CGRect, behind type: CGRect, size: CGFloat) -> Bool {
        let low = min(ink.maxY, type.maxY) - max(ink.minY, type.minY)
        return ink.minX > type.maxX - size * 0.5 && ink.minX < type.maxX + size * 2.5
            && low > min(ink.height, type.height) * 0.4 && ink.height < max(type.height, size) * 2.5
    }

    /// Which of the new lines belong to writing that someone changes: those in
    /// it and close to it, and what goes on from there.
    /// - Parameter letter: how high its letters are.
    static func around(_ area: CGRect, letter: CGFloat, _ new: [CGRect]) -> Set<Int> {
        var area = area, found: Set<Int> = [], isDone = false
        while !isDone {
            isDone = true
            let near = area.insetBy(dx: -letter * 1.6, dy: -letter * 0.9)
            for (number, rect) in new.enumerated() where !found.contains(number) && near.contains(CGPoint(x: min(rect.midX, rect.minX + letter), y: rect.midY)) {
                found.insert(number)
                area = area.isNull ? rect : area.union(rect)
                isDone = false
            }
        }
        return found
    }

    /// Small, and in the type or close to it. Whoever goes on beside it writes
    /// something larger, or further away.
    static func isLate(_ ink: CGRect, for type: CGRect, size: CGFloat) -> Bool {
        ink.width < max(type.width * 0.5, size * 1.5) && ink.height < max(type.height * 0.75, size)
            && type.insetBy(dx: -size * 0.8, dy: -size * 0.8).contains(CGPoint(x: ink.midX, y: ink.midY))
    }
}
