//
//  InkCanvas.swift
//  ReviewFeature
//

import PencilKit
import SwiftUI
import UIKit

// MARK: - Driver

/// Keeps one `PKCanvasView` and one surface of the `InkModel` in step.
@MainActor
final class InkCanvasDriver: NSObject {
    let canvas = PKCanvasView()
    var onInkChange: (() -> Void)?

    private let ink: InkModel
    private let surface: InkSurface
    private var applied: InkCanvasState?
    /// The canvas reports every new drawing, also the ones put there by
    /// `reload()`. Only what follows a touch of the user is new ink.
    private var isUserInk = false

    init(ink: InkModel, surface: InkSurface) {
        self.ink = ink
        self.surface = surface
        super.init()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.accessibilityIdentifier = surface == .page ? "review.ink.page" : "review.ink.card"
        canvas.delegate = self
        let pencil = UIPencilInteraction()
        pencil.delegate = self
        canvas.addInteraction(pencil)
    }

    func apply(_ state: InkCanvasState) {
        guard state != applied else { return }
        if applied?.tool != state.tool { canvas.tool = state.tool.pencilKitTool }
        canvas.drawingPolicy = state.allowsFinger ? .anyInput : .pencilOnly
        canvas.overrideUserInterfaceStyle = state.style
        canvas.isHidden = !state.isVisible
        let needsReload = applied?.generation != state.generation
        applied = state
        if needsReload { reload() }
    }

    private func reload() {
        let drawing = ink.sheet(on: surface).drawing
        isUserInk = false
        canvas.drawing = drawing
        if drawing.strokes.isEmpty, canvas.isScrollEnabled {
            canvas.setContentOffset(.zero, animated: false)
        }
        onInkChange?()
    }
}

extension InkCanvasDriver: PKCanvasViewDelegate {
    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        isUserInk = true
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard isUserInk else { return }
        ink.record(canvasView.drawing, on: surface)
        onInkChange?()
    }
}

extension InkCanvasDriver: UIPencilInteractionDelegate {
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard UIPencilInteraction.preferredTapAction != .ignore else { return }
        ink.toggleEraser()
    }
}

// MARK: - SwiftUI canvas

/// The side page (scrolls, grows with the ink), and the layer above a card
/// drawn by the built-in renderer (fixed, as large as the card area).
struct InkCanvas: UIViewRepresentable {
    let ink: InkModel
    let surface: InkSurface
    let state: InkCanvasState

    func makeCoordinator() -> InkCanvasDriver {
        InkCanvasDriver(ink: ink, surface: surface)
    }

    func makeUIView(context: Context) -> InkCanvasContainer {
        InkCanvasContainer(driver: context.coordinator, scrolls: surface == .page)
    }

    func updateUIView(_ view: InkCanvasContainer, context: Context) {
        context.coordinator.apply(state)
    }
}

final class InkCanvasContainer: UIView {
    private let canvas: PKCanvasView
    private let scrolls: Bool

    init(driver: InkCanvasDriver, scrolls: Bool) {
        canvas = driver.canvas
        self.scrolls = scrolls
        super.init(frame: .zero)
        canvas.isScrollEnabled = scrolls
        canvas.alwaysBounceVertical = scrolls
        addSubview(canvas)
        driver.onInkChange = { [weak self] in self?.updatePaper() }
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
        let paper = scrolls
            ? InkPaper.size(viewport: bounds.size, ink: drawing.strokes.isEmpty ? nil : drawing.bounds)
            : bounds.size
        if canvas.contentSize != paper { canvas.contentSize = paper }
    }
}

// MARK: - Web card layer

/// Ink on a card drawn by the web view. The canvas sits inside the web view's
/// own scroll view, so ink and card scroll as one.
@MainActor
final class InkWebLayer {
    private let driver: InkCanvasDriver
    private weak var scrollView: UIScrollView?
    private var observation: NSKeyValueObservation?
    private let cardTouchTypes: [NSNumber]

    init(ink: InkModel, scrollView: UIScrollView) {
        driver = InkCanvasDriver(ink: ink, surface: .card)
        self.scrollView = scrollView
        cardTouchTypes = scrollView.panGestureRecognizer.allowedTouchTypes
        driver.canvas.isScrollEnabled = false
        scrollView.addSubview(driver.canvas)
        observation = scrollView.observe(\.contentSize) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.layout() }
        }
    }

    func apply(_ state: InkCanvasState) {
        driver.apply(state)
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

    private func layout() {
        guard let scrollView else { return }
        let size = CGSize(
            width: max(scrollView.contentSize.width, scrollView.bounds.width),
            height: max(scrollView.contentSize.height, scrollView.bounds.height)
        )
        guard driver.canvas.frame.size != size else { return }
        driver.canvas.frame = CGRect(origin: .zero, size: size)
        driver.canvas.contentSize = size
    }
}
