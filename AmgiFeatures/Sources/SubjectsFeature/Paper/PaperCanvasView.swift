//
//  PaperCanvasView.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import UIKit

/// A PencilKit canvas with its own undo history. With the one of the window,
/// "Undo" could change a page that is no longer on screen.
final class PaperCanvasView: PKCanvasView, TakesPenWishes {
    private let history = PenHistory()
    var onWindowChange: (() -> Void)?
    var onWish: ((PenWish) -> Bool)?
    var onScratch: ((Scribble, _ ink: [PKStroke]) -> [Doomed])?
    var hasBoxes = false
    var onTrail: (([CGPoint]?) -> Void)?
    var onErase: ((_ rubber: Rubber?, _ isEnd: Bool) -> Void)?

    override var undoManager: UndoManager? { history }

    // The lasso makes the canvas the first responder. That is no reason for a
    // keyboard.
    private let noKeyboard = UIView()
    override var inputView: UIView? { noKeyboard }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        mayShow(action) && super.canPerformAction(action, withSender: sender)
    }

    private let quiet = QuietMenu()

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        quiet.look(at: self)
        return super.hitTest(point, with: event)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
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
    var isOnDarkPaper: Bool {
        get { overrideUserInterfaceStyle == .dark }
        set { if newValue != isOnDarkPaper { overrideUserInterfaceStyle = newValue ? .dark : .light } }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?()
    }

    /// Paper on the left of the slide. PencilKit has no places below zero, so
    /// its ink lies further to the right than on the page.
    private(set) var shift: CGFloat = 0

    /// The ink with its places on the page.
    var ink: PKDrawing {
        get { shift == 0 ? drawing : drawing.transformed(using: CGAffineTransform(translationX: -shift, y: 0)) }
        set { drawing = shift == 0 ? newValue : newValue.transformed(using: CGAffineTransform(translationX: shift, y: 0)) }
    }

    /// From places on the canvas to those on the page.
    var toPage: CGAffineTransform { CGAffineTransform(translationX: -shift, y: 0) }

    /// Shows ink that was not just written: there is nothing to undo.
    func load(_ newDrawing: PKDrawing) {
        ink = newDrawing
        history.removeAllActions()
    }

    /// What could be undone has the old places, so that is over.
    func set(shift new: CGFloat) {
        guard new != shift else { return }
        let old = ink
        shift = new
        load(old)
    }

    /// Paper that is `scale` times as large on screen. PencilKit draws the ink
    /// at that size, so it stays sharp.
    func setPaper(size: CGSize, scale: CGFloat) {
        minimumZoomScale = min(minimumZoomScale, scale)
        maximumZoomScale = max(maximumZoomScale, scale)
        if zoomScale != scale { zoomScale = scale }
        minimumZoomScale = scale
        maximumZoomScale = scale
        let content = CGSize(width: size.width * scale, height: size.height * scale)
        if contentSize != content { contentSize = content }
    }
}

extension PKDrawing {
    /// A picture of the ink, or `nil` for empty paper.
    func picture(scale: CGFloat = 2) -> UIImage? {
        guard !strokes.isEmpty, !bounds.isEmpty else { return nil }
        return picture(of: bounds.insetBy(dx: -12, dy: -12), scale: scale)
    }

    /// In the colours for its paper, whatever the theme of the app.
    func picture(of rect: CGRect, scale: CGFloat, isDark: Bool = false) -> UIImage {
        var picture = UIImage()
        UITraitCollection(userInterfaceStyle: isDark ? .dark : .light).performAsCurrent {
            picture = image(from: rect, scale: scale)
        }
        return picture
    }
}
