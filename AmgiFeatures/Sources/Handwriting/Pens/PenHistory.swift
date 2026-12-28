//
//  PenHistory.swift
//  Handwriting
//

package import Foundation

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

    package override func undo() {
        if !canRedo { taken = [] }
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
        taken = []
    }

    package override func undoMenuTitle(forUndoActionName name: String) -> String {
        super.undoMenuTitle(forUndoActionName: name.hasPrefix(Self.mark) ? "" : name)
    }

    package override func redoMenuTitle(forUndoActionName name: String) -> String {
        super.redoMenuTitle(forUndoActionName: name.hasPrefix(Self.mark) ? "" : name)
    }
}
