//
//  PenHistory.swift
//  Handwriting
//

package import Foundation
package import PencilKit

/// What can be undone on one paper. A line that came in pieces was several
/// steps for the iPad, but it is one for whoever drew it.
package final class PenHistory: UndoManager {
    private struct Join {
        /// The pieces, and everything that was drawn since the first of them.
        var steps: Int
        /// The paper is as it was before all of them.
        var isUndone: () -> Bool
        /// Brings back what was drawn after the line, when there is something.
        var others: (() -> Void)?
    }

    private var joins: [String: Join] = [:]
    /// Steps that began with a line of the pen that is gone. Each looks at
    /// everything there is, and says later whether it is still the same.
    private var scribbles: [String: () -> () -> Bool] = [:]
    /// The lines on the paper.
    package var ink: (() -> [PKStroke.Mark])?
    /// How many steps each "Redo" has to take.
    private var taken: [Int] = []
    /// Only a mark, and nothing to read.
    private static let mark = "PenHistory."

    /// The step that was just registered belongs to those before it.
    func join(_ steps: Int, isUndone: @escaping () -> Bool, others: (() -> Void)?) {
        let name = Self.mark + UUID().uuidString
        joins[name] = Join(steps: steps, isUndone: isUndone, others: others)
        setActionName(name)
    }

    /// The step that was just registered came from a scribble, and "Undo"
    /// brings back what was there before that. The paper still has the scribble
    /// as a step of its own, which nobody sees any more: it goes with this one.
    package func skipScribble(_ look: @escaping () -> () -> Bool) {
        let name = Self.mark + UUID().uuidString
        scribbles[name] = look
        setActionName(name)
    }

    /// - Returns: whether the step below changed nothing that anyone can see.
    private func skipsOne(_ look: () -> () -> Bool) -> Bool {
        guard canUndo, !undoActionName.hasPrefix(Self.mark) else { return false }
        let isSame = look(), lines = ink?()
        super.undo()
        if isSame(), lines == ink?() { return true }
        super.redo()
        return false
    }

    package override func undo() {
        if !canRedo { taken = [] }
        if let look = scribbles[undoActionName] {
            super.undo()
            return taken.append(skipsOne(look) ? 2 : 1)
        }
        guard let join = joins[undoActionName] else {
            taken.append(1)
            return super.undo()
        }
        super.undo()
        var steps = 1
        while steps <= join.steps, canUndo, !join.isUndone() {
            super.undo()
            steps += 1
        }
        if let others = join.others { others() } else { taken.append(steps) }
    }

    package override func redo() {
        for _ in 0..<(taken.popLast() ?? 1) where canRedo { super.redo() }
    }

    package override func removeAllActions() {
        super.removeAllActions()
        joins = [:]
        scribbles = [:]
        taken = []
    }

    package override func undoMenuTitle(forUndoActionName name: String) -> String {
        super.undoMenuTitle(forUndoActionName: name.hasPrefix(Self.mark) ? "" : name)
    }

    package override func redoMenuTitle(forUndoActionName name: String) -> String {
        super.redoMenuTitle(forUndoActionName: name.hasPrefix(Self.mark) ? "" : name)
    }
}
