//
//  InkCanvas.swift
//  ReviewFeature
//

import AppShared
import Handwriting
import PencilKit
import SwiftUI
import UIKit

// MARK: - Canvas view

/// Keeps its own undo history. The one of the window would still hold strokes
/// of a card that has already left the screen.
final class InkCanvasView: PKCanvasView {
    private let history = PenHistory()
    var onWindowChange: (() -> Void)?
    var onNewHistory: (() -> Void)?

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

    override func didMoveToWindow() {
        super.didMoveToWindow()
        history.ink = { [weak self] in self?.drawing.strokes.map(\.mark) ?? [] }
        onWindowChange?()
    }

    /// New paper: nothing from before can be undone.
    func startOver(with newDrawing: PKDrawing) {
        drawing = newDrawing
        history.removeAllActions()
        onNewHistory?()
    }

    /// A change by the app that the user can take back.
    func replaceInk(with newDrawing: PKDrawing) {
        let old = drawing
        guard old != newDrawing else { return }
        history.registerUndo(withTarget: self, selector: #selector(restore), object: InkSnapshot(drawing: old))
        drawing = newDrawing
    }

    @objc private func restore(_ snapshot: InkSnapshot) {
        replaceInk(with: snapshot.drawing)
    }
}

private final class InkSnapshot: NSObject {
    let drawing: PKDrawing

    init(drawing: PKDrawing) { self.drawing = drawing }
}

// MARK: - Driver

/// Keeps one canvas and one surface of the `InkModel` in step.
@MainActor
final class InkCanvasDriver: NSObject {
    let canvas = InkCanvasView()
    /// `true` when the app put other ink on the canvas, `false` for a stroke.
    var onInkChange: ((_ isOtherInk: Bool) -> Void)?
    var onWritingEnd: (() -> Void)?
    var isWriting: Bool { ink.tools.isWriting(on: canvas) }

    private let ink: InkModel
    private let surface: InkSurface
    private var applied: InkCanvasState?
    private var isReloading = false

    init(ink: InkModel, surface: InkSurface) {
        self.ink = ink
        self.surface = surface
        super.init()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.accessibilityIdentifier = surface == .page ? "review.ink.page" : "review.ink.card"
        canvas.delegate = self
        canvas.onWindowChange = { [weak self] in self?.activate() }
        canvas.onNewHistory = { [weak ink] in ink?.tools.lookAtHistory() }
        ink.tools.attach(canvas)
    }

    func apply(_ state: InkCanvasState) {
        guard state != applied else { return }
        let old = applied
        applied = state
        canvas.drawingPolicy = state.allowsFinger ? .anyInput : .pencilOnly
        canvas.overrideUserInterfaceStyle = state.style
        canvas.isHidden = !state.isVisible
        if old?.generation != state.generation { reload() }
        guard old?.isVisible != state.isVisible || old?.style != state.style else { return }
        // SwiftUI is in the middle of an update here.
        Task { [weak self] in self?.activate() }
    }

    private func reload() {
        isReloading = true
        defer { isReloading = false }
        let drawing = ink.drawing(on: surface)
        canvas.startOver(with: drawing)
        if drawing.strokes.isEmpty, canvas.isScrollEnabled {
            canvas.setContentOffset(.zero, animated: false)
        }
        onInkChange?(true)
    }

    /// The pens write here now.
    private func activate() {
        guard applied?.isVisible == true, canvas.window != nil else { return }
        ink.activate(canvas)
    }
}

extension InkCanvasDriver: PKCanvasViewDelegate {
    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        ink.tools.began(on: canvas)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        ink.tools.ended()
        ink.strokeEnded(on: canvas)
        onWritingEnd?()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isReloading else { return }
        ink.record(canvasView.drawing, on: surface)
        onInkChange?(false)
    }
}

// MARK: - SwiftUI canvas

/// The side page: scrolls, and grows with the ink.
struct InkCanvas: UIViewRepresentable {
    let ink: InkModel
    let state: InkCanvasState

    func makeCoordinator() -> InkCanvasDriver {
        InkCanvasDriver(ink: ink, surface: .page)
    }

    func makeUIView(context: Context) -> InkCanvasContainer {
        InkCanvasContainer(driver: context.coordinator)
    }

    func updateUIView(_ view: InkCanvasContainer, context: Context) {
        context.coordinator.apply(state)
    }
}

final class InkCanvasContainer: UIView {
    private let canvas: InkCanvasView

    init(driver: InkCanvasDriver) {
        canvas = driver.canvas
        super.init(frame: .zero)
        canvas.alwaysBounceVertical = true
        addSubview(canvas)
        driver.onInkChange = { [weak self] _ in self?.updatePaper() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        updatePaper()
    }

    private func updatePaper() {
        let drawing = canvas.drawing
        let paper = InkPaper.size(viewport: bounds.size, ink: drawing.strokes.isEmpty ? nil : drawing.bounds)
        if canvas.contentSize != paper { canvas.contentSize = paper }
    }
}

// MARK: - Web card layer

/// Ink on a card drawn by the web view. The canvas sits inside the web view's
/// own scroll view, so ink and card scroll as one.
@MainActor
final class InkWebLayer: NSObject {
    private let driver: InkCanvasDriver
    private weak var scrollView: UIScrollView?
    private var observations: [NSKeyValueObservation] = []
    private let cardTouchTypes: [NSNumber]
    private let fingerTap = UITapGestureRecognizer()
    /// Called with a tap of a finger or pointer, in the card's own coordinates.
    var onFingerTap: ((CGPoint) -> Void)?
    /// Called with the end of the writing when the card needs more paper below
    /// it, and whenever another card's ink takes the place of the last one's.
    var onPaperChange: ((CGFloat) -> Void)?

    var isVisible: Bool { !driver.canvas.isHidden }

    /// The lowest point of the ink, in the card's own coordinates.
    var inkBottom: CGFloat {
        let drawing = driver.canvas.drawing
        return drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY
    }

    init(ink: InkModel, scrollView: UIScrollView) {
        driver = InkCanvasDriver(ink: ink, surface: .card)
        self.scrollView = scrollView
        cardTouchTypes = scrollView.panGestureRecognizer.allowedTouchTypes
        super.init()
        driver.canvas.isScrollEnabled = false
        // The canvas covers the card, so links and players below it would not
        // hear a finger any more.
        fingerTap.allowedTouchTypes = [UITouch.TouchType.direct, .indirectPointer].map { NSNumber(value: $0.rawValue) }
        fingerTap.addTarget(self, action: #selector(tapped))
        driver.canvas.addGestureRecognizer(fingerTap)
        scrollView.addSubview(driver.canvas)
        observations = [
            scrollView.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.layout() } },
            scrollView.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.layout() } },
        ]
        driver.onInkChange = { [weak self] isOtherInk in self?.updatePaper(isOtherInk: isOtherInk) }
        driver.onWritingEnd = { [weak self] in self?.layout() }
    }

    func apply(_ state: InkCanvasState) {
        driver.apply(state)
        fingerTap.isEnabled = !state.allowsFinger
        guard let scrollView else { return }
        let pan = scrollView.panGestureRecognizer
        // While writing, the pencil must never scroll the card. A finger that
        // draws leaves scrolling to two fingers.
        pan.allowedTouchTypes = state.isVisible
            ? cardTouchTypes.filter { $0.intValue != UITouch.TouchType.pencil.rawValue }
            : cardTouchTypes
        pan.minimumNumberOfTouches = state.isVisible && state.allowsFinger ? 2 : 1
        scrollView.bringSubviewToFront(driver.canvas)
        layout()
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        onFingerTap?(recognizer.location(in: driver.canvas))
    }

    private func updatePaper(isOtherInk: Bool) {
        guard let scrollView else { return }
        let bottom = inkBottom
        if isOtherInk || bottom + scrollView.bounds.height * 0.4 > scrollView.contentSize.height {
            onPaperChange?(bottom)
        }
    }

    /// Never during a stroke: a canvas that changes its size would drop it.
    private func layout() {
        guard let scrollView, !driver.isWriting else { return }
        let size = CGSize(
            width: max(scrollView.contentSize.width, scrollView.bounds.width),
            height: max(scrollView.contentSize.height, scrollView.bounds.height)
        )
        if driver.canvas.contentSize != size { driver.canvas.contentSize = size }
        driver.canvas.cover(visible: scrollView.bounds)
    }
}
