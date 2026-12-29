//
//  PKCanvasView+Menu.swift
//  Handwriting
//

package import PencilKit

extension PKCanvasView {
    /// A finger on empty paper opens “Select All” and “Insert Space” by itself.
    /// Our paper has its own menu there, and what PencilKit selects gets no
    /// frame. What its lasso has caught keeps the menu.
    package func mayShow(_ action: Selector) -> Bool {
        tool is PKLassoTool || action == Selector(("undo:")) || action == Selector(("redo:"))
    }
}
