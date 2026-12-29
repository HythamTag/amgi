//
//  InkWindow.swift
//  AppShared
//

package import CoreGraphics
package import PencilKit
import UIKit

/// Which part of a large sheet a canvas covers.
///
/// A canvas needs memory for every point of its frame. One that is as large as
/// a long card or a zoomed page would need far more than the screen, so it
/// covers what is on screen and a little around it, and scrolls to that part.
package enum InkWindow {
    /// More than the screen, so that the canvas need not follow every step of
    /// a scroll and a pinch does not show its edge at once.
    static let margin: CGFloat = 1.5

    /// `visible` is the screen in the coordinates of the sheet. It may reach
    /// beyond the sheet or lie beside it.
    package static func frame(sheet: CGSize, visible: CGRect, current: CGRect) -> CGRect {
        let size = CGSize(
            width: min(sheet.width, (visible.width * margin).rounded(.up)),
            height: min(sheet.height, (visible.height * margin).rounded(.up))
        )
        let whole = CGRect(origin: .zero, size: sheet)
        let needed = visible.intersection(whole)
        // A frame that was read back from a view can be a hair off.
        let isSameSize = abs(current.width - size.width) < 1 && abs(current.height - size.height) < 1
        if isSameSize, whole.insetBy(dx: -1, dy: -1).contains(current),
           needed.isNull || current.insetBy(dx: -1, dy: -1).contains(needed) { return current }
        return CGRect(
            x: min(max(visible.midX - size.width / 2, 0), sheet.width - size.width).rounded(.down),
            y: min(max(visible.midY - size.height / 2, 0), sheet.height - size.height).rounded(.down),
            width: size.width, height: size.height
        )
    }
}

extension PKCanvasView {
    /// Lays the canvas over the visible part of its sheet, which is as large
    /// as its content. Never call it during a stroke: a canvas that changes its
    /// size would drop it.
    /// - Parameter corner: where the sheet starts in the superview.
    package func cover(visible: CGRect, from corner: CGPoint = .zero) {
        let part = InkWindow.frame(
            sheet: contentSize, visible: visible.offsetBy(dx: -corner.x, dy: -corner.y), current: frame.offsetBy(dx: -corner.x, dy: -corner.y)
        )
        let new = part.offsetBy(dx: corner.x, dy: corner.y)
        guard new != frame || contentOffset != part.origin else { return }
        frame = new
        contentOffset = part.origin
    }
}
