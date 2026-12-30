//
//  PenCare.swift
//  Handwriting
//

import AppCore
import Foundation
import PencilKit
import UIKit

extension PKCanvasView {
    /// Somewhere between the beginning and the end of a line.
    var isInLine: Bool {
        switch drawingGestureRecognizer.state {
        case .began, .changed: true
        default: false
        }
    }
}

/// Sees to it that every line ends when the pen goes up.
///
/// PencilKit can miss the end of a line, such as when a hand comes down right
/// after the pencil. It waits for that end forever then: the paper takes no
/// more ink, it cannot be moved, and nothing on it is saved.
@MainActor
final class PenCare {
    private struct Watch {
        /// The pen is up again.
        var isOver: () -> Bool
        /// So often the line still had no end.
        var looks = 0
    }

    /// It takes ink again, but it doesn't have the line that was stuck.
    var onFree: ((PKCanvasView) -> Void)?
    /// The tests have no pencil, so they have their own answers.
    var isInLine: (PKCanvasView) -> Bool = { $0.isInLine }
    /// Turned off and on, a gesture lets go of everything.
    var letGo: (PKCanvasView) -> Void = {
        $0.drawingGestureRecognizer.isEnabled = false
        $0.drawingGestureRecognizer.isEnabled = true
    }

    private var watches: [ObjectIdentifier: Watch] = [:]
    /// The end usually comes at once, together with the pen.
    private static let step: Duration = .milliseconds(60), patience = 3

    /// The pen came down.
    func began(on canvas: PKCanvasView, isOver: @escaping () -> Bool) {
        let id = ObjectIdentifier(canvas)
        if let old = watches[id] {
            // This is the next line, and the paper is still at the one before.
            if old.isOver(), isInLine(canvas) { free(canvas) }
            watches[id] = Watch(isOver: isOver)
            return
        }
        watches[id] = Watch(isOver: isOver)
        Task { [weak self, weak canvas] in
            repeat { try? await Task.sleep(for: Self.step) } while self?.goesOn(id, canvas) == true
        }
    }

    /// - Returns: `false` when there is nothing left to look after.
    private func goesOn(_ id: ObjectIdentifier, _ canvas: PKCanvasView?) -> Bool {
        guard let canvas, let watch = watches[id] else {
            watches[id] = nil
            return false
        }
        guard watch.isOver() else { return true }
        guard isInLine(canvas) else {
            watches[id] = nil
            return false
        }
        guard watch.looks + 1 >= Self.patience else {
            watches[id]?.looks += 1
            return true
        }
        watches[id] = nil
        free(canvas)
        return false
    }

    private func free(_ canvas: PKCanvasView) {
        LastSteps.note("a line had no end, so its page was set free")
        letGo(canvas)
        onFree?(canvas)
    }
}
