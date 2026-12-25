//
//  InkNotebook.swift
//  ReviewFeature
//

import AnkiKit
import CoreGraphics
import PencilKit

/// The two places the reviewer can hold ink.
enum InkSurface: Hashable {
    case card
    case page
}

/// Ink for the card under review. Every attempt starts on clean paper; the ink
/// of the attempt before is kept so that undoing a review brings it back.
struct InkNotebook {
    /// What identifies an attempt. The card alone is not enough: a card graded
    /// "Again" can come straight back.
    struct Position: Equatable {
        var cardId: CardID?
        var reviewed: Int
        var undone: Int
    }

    private var position: Position?
    private var drawings: [InkSurface: PKDrawing] = [:]
    private(set) var previous: (cardId: CardID, drawings: [InkSurface: PKDrawing])?
    private var isRestoring = false

    subscript(surface: InkSurface) -> PKDrawing {
        get { drawings[surface] ?? PKDrawing() }
        set { drawings[surface] = newValue }
    }

    /// Returns whether the ink on screen has to be replaced.
    mutating func move(to new: Position) -> Bool {
        guard new.cardId != nil else { return false }
        guard let old = position else {
            position = new
            return false
        }
        guard new != old else { return false }
        position = new

        // The undo count can rise before the card itself changes back.
        if new.undone > old.undone { isRestoring = true }
        if isRestoring, let previous, previous.cardId == new.cardId {
            drawings = previous.drawings
            self.previous = nil
            isRestoring = false
            return true
        }

        guard new.cardId != old.cardId || new.reviewed > old.reviewed else { return false }
        isRestoring = false
        if let cardId = old.cardId, drawings.values.contains(where: { !$0.strokes.isEmpty }) {
            previous = (cardId, drawings)
        }
        drawings = [:]
        return true
    }
}

/// Size of the side page: never narrower than its ink, and always with free
/// paper below the last line.
enum InkPaper {
    static func size(viewport: CGSize, ink: CGRect?) -> CGSize {
        CGSize(
            width: max(viewport.width, ink?.maxX ?? 0),
            height: max(viewport.height * 2, (ink?.maxY ?? 0) + viewport.height)
        )
    }
}
