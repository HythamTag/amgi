//
//  PaperCanvasView.swift
//  Handwriting
//

package import PencilKit
package import UIKit

/// A PencilKit canvas with its own undo history. With the one of the window,
/// "Undo" could change a page that is no longer on screen.
package final class PaperCanvasView: PKCanvasView, TakesPenWishes {
    private let history = PenHistory()
    package var onWindowChange: (() -> Void)?
    package var onWish: ((PenWish) -> Bool)?
    package var onScratch: ((Scribble, _ ink: [PKStroke]) -> [Doomed])?
    package var hasBoxes = false
    package var onTrail: (([CGPoint]?) -> Void)?
    package var onErase: ((_ rubber: Rubber?, _ isEnd: Bool) -> Void)?

    override package var undoManager: UndoManager? { history }

    // The lasso makes the canvas the first responder. That is no reason for a
    // keyboard.
    private let noKeyboard = UIView()
    override package var inputView: UIView? { noKeyboard }

    override package func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        mayShow(action) && super.canPerformAction(action, withSender: sender)
    }

    private let quiet = QuietMenu()

    override package func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        quiet.look(at: self)
        return super.hitTest(point, with: event)
    }

    override package init(frame: CGRect) {
        super.init(frame: frame)
        history.ink = { [weak self] in self?.drawing.strokes.map(\.mark) ?? [] }
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        backgroundColor = .clear
        isOpaque = false
        contentInsetAdjustmentBehavior = .never
        // Paper keeps its colour in every theme, so ink does too.
        overrideUserInterfaceStyle = .light
    }

    /// On dark paper PencilKit draws black ink white. The ink itself stays
    /// the same, so the paper can change at any time.
    package var isOnDarkPaper: Bool {
        get { overrideUserInterfaceStyle == .dark }
        set { if newValue != isOnDarkPaper { overrideUserInterfaceStyle = newValue ? .dark : .light } }
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { nil }

    override package func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?()
    }

    /// Paper on the left of the slide. PencilKit has no places below zero, so
    /// its ink lies further to the right than on the page.
    package private(set) var shift: CGFloat = 0

    /// The ink with its places on the page.
    package var ink: PKDrawing {
        get { shift == 0 ? drawing : drawing.transformed(using: CGAffineTransform(translationX: -shift, y: 0)) }
        set { drawing = shift == 0 ? newValue : newValue.transformed(using: CGAffineTransform(translationX: shift, y: 0)) }
    }

    /// From places on the canvas to those on the page.
    package var toPage: CGAffineTransform { CGAffineTransform(translationX: -shift, y: 0) }

    /// Shows ink that was not just written: there is nothing to undo.
    package func load(_ newDrawing: PKDrawing) {
        ink = newDrawing
        history.removeAllActions()
    }

    /// What could be undone has the old places, so that is over.
    package func set(shift new: CGFloat) {
        guard new != shift else { return }
        let old = ink
        shift = new
        load(old)
    }

    /// Paper that is `scale` times as large on screen. PencilKit draws the ink
    /// at that size, so it stays sharp.
    package func setPaper(size: CGSize, scale: CGFloat) {
        minimumZoomScale = min(minimumZoomScale, scale)
        maximumZoomScale = max(maximumZoomScale, scale)
        if zoomScale != scale { zoomScale = scale }
        minimumZoomScale = scale
        maximumZoomScale = scale
        let content = CGSize(width: size.width * scale, height: size.height * scale)
        if contentSize != content { contentSize = content }
    }
}
