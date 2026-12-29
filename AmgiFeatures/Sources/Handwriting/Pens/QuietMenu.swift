//
//  QuietMenu.swift
//  Handwriting
//

package import PencilKit

/// PencilKit opens “Select All” and “Insert Space” from views of its own, and
/// never asks the canvas about it. So it does not hear a finger that rests on
/// the paper. With the lasso in the hand it does: its menu belongs to that.
@MainActor
package final class QuietMenu {
    private var taken: [(view: WeakView, menu: UIEditMenuInteraction)] = []

    private struct WeakView { weak var view: UIView? }

    package init() {}

    /// Before every touch, because PencilKit makes these parts when it needs
    /// them.
    package func look(at canvas: PKCanvasView) {
        let isQuiet = !(canvas.tool is PKLassoTool)
        if isQuiet {
            for view in Self.views(in: canvas) {
                for case let menu as UIEditMenuInteraction in view.interactions {
                    view.removeInteraction(menu)
                    taken.append((WeakView(view: view), menu))
                }
            }
        } else {
            for (place, menu) in taken { place.view?.addInteraction(menu) }
            taken = []
        }
        for view in Self.views(in: canvas) {
            for press in view.gestureRecognizers ?? [] where press is UILongPressGestureRecognizer && Self.isTheirs(press) && press.isEnabled == isQuiet { press.isEnabled = !isQuiet }
        }
    }

    private static func views(in canvas: PKCanvasView) -> [UIView] {
        [canvas] + canvas.subviews.flatMap { [$0] + $0.subviews }
    }

    /// Not one of the app.
    private static func isTheirs(_ press: UIGestureRecognizer) -> Bool {
        func isOurs(_ thing: AnyObject) -> Bool { Bundle(for: type(of: thing)).bundlePath.hasPrefix(Bundle.main.bundlePath) }
        return !isOurs(press) && press.delegate.map { !isOurs($0) } != false
    }
}
