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

/// One surface's ink with its own undo history. The history lives here and not
/// in `PKCanvasView.undoManager`, which belongs to the window and would keep
/// strokes of a card that has already left the screen.
struct InkSheet {
    static let historyLimit = 100

    private(set) var drawing = PKDrawing()
    private var undoStack: [PKDrawing] = []
    private var redoStack: [PKDrawing] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var isEmpty: Bool { drawing.strokes.isEmpty }

    mutating func record(_ newDrawing: PKDrawing) {
        undoStack.append(drawing)
        if undoStack.count > Self.historyLimit { undoStack.removeFirst() }
        redoStack.removeAll()
        drawing = newDrawing
    }

    mutating func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(drawing)
        drawing = last
    }

    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(drawing)
        drawing = next
    }

    mutating func clear() {
        record(PKDrawing())
    }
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
    private var sheets: [InkSurface: InkSheet] = [:]
    private var previous: (cardId: CardID, sheets: [InkSurface: InkSheet])?
    private var isRestoring = false

    subscript(surface: InkSurface) -> InkSheet {
        get { sheets[surface] ?? InkSheet() }
        set { sheets[surface] = newValue }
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
            sheets = previous.sheets
            self.previous = nil
            isRestoring = false
            return true
        }

        guard new.cardId != old.cardId || new.reviewed > old.reviewed else { return false }
        isRestoring = false
        if let cardId = old.cardId, sheets.values.contains(where: { !$0.isEmpty }) {
            previous = (cardId, sheets)
        }
        sheets = [:]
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
