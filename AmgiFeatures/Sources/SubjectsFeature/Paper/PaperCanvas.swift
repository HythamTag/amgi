//
//  PaperCanvas.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UIKit

/// Empty paper without an end: it grows while someone writes on it.
struct PaperCanvas: UIViewRepresentable {
    /// Read once. Give the view another `id` to show other ink.
    let drawing: PKDrawing
    let tools: WritingTools
    /// How wide the paper is, whatever the size of the view.
    let width: CGFloat
    /// The lines or dots on it. Without one it is white and empty.
    var paper: Paper?
    let onChange: (PKDrawing) -> Void

    func makeUIView(context: Context) -> PaperCanvasContainer {
        let view = PaperCanvasContainer(drawing: drawing, tools: tools, width: width, onChange: onChange)
        view.colour = context.environment.pageColour
        view.paper = paper
        return view
    }

    func updateUIView(_ view: PaperCanvasContainer, context: Context) {
        view.onChange = onChange
        view.colour = context.environment.pageColour
        view.paper = paper
    }
}

final class PaperCanvasContainer: UIView, PKCanvasViewDelegate {
    let canvas = PaperCanvasView(frame: .zero)
    var onChange: (PKDrawing) -> Void
    var paper: Paper? {
        didSet { if paper != oldValue { showPaper() } }
    }
    /// As the pages of the document that it lies beside.
    var colour = PrintColour.white {
        didSet { if colour != oldValue { showPaper() } }
    }

    private var tint: PaperTint { colour.shown(paper?.tint ?? .white) }

    /// Below the ink, as large as the screen: it scrolls with the paper.
    private let ground = UIView()
    private let pattern = BoardPaperView()
    private let tools: WritingTools
    private let paperWidth: CGFloat
    private var isLoading = true
    private var waitsForPen = false
    private lazy var pencil = PencilGuard(paper: self)

    private var scale: CGFloat { max(bounds.width, 1) / paperWidth }

    init(drawing: PKDrawing, tools: WritingTools, width: CGFloat, onChange: @escaping (PKDrawing) -> Void) {
        self.tools = tools
        self.onChange = onChange
        paperWidth = width
        super.init(frame: .zero)
        backgroundColor = .white
        canvas.alwaysBounceVertical = true
        canvas.contentInset.bottom = WritingTools.barHeight
        canvas.accessibilityIdentifier = "subjects.paper"
        ground.isHidden = true
        ground.isUserInteractionEnabled = false
        ground.addSubview(pattern)
        addSubview(ground)
        addSubview(canvas)
        canvas.delegate = self
        canvas.load(drawing)
        isLoading = false
        canvas.onWindowChange = { [weak self] in self?.activate() }
        tools.attach(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func activate() {
        guard canvas.window != nil else { return pencil.release() }
        pencil.hold()
        tools.activate(canvas)
        // On empty paper there is nothing to rub out or to loop.
        guard canvas.drawing.strokes.isEmpty else { return }
        Task { [tools] in tools.takePen() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A list or a sheet can come around it later.
        if window != nil { pencil.hold() }
        guard bounds.width > 0, canvas.frame != bounds else { return }
        // A canvas that changes its size would drop the line under the pen.
        guard !tools.isWriting(on: canvas) else { return layoutAfterThisLine() }
        let top = canvas.contentOffset.y / max(canvas.zoomScale, 0.01)
        canvas.frame = bounds
        updatePaper()
        canvas.contentOffset = CGPoint(x: 0, y: max(top * scale, 0))
        placePaper()
    }

    private func showPaper() {
        backgroundColor = tint.color
        canvas.isOnDarkPaper = tint.isDark
        ground.isHidden = paper == nil
        placePaper()
        if tools.isActive(canvas) { tools.activate(canvas) }
    }

    private func placePaper() {
        guard var paper, bounds.width > 0 else { return }
        paper.tint = tint
        let seen = CGRect(origin: CGPoint(x: 0, y: canvas.contentOffset.y), size: bounds.size)
        ground.frame = bounds
        ground.bounds.origin = seen.origin
        pattern.show(paper, scale: scale, pinch: 1, visible: seen)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { placePaper() }

    private func layoutAfterThisLine() {
        guard !waitsForPen else { return }
        waitsForPen = true
        Task { [weak self, tools] in
            await tools.rests(share: 0)
            self?.waitsForPen = false
            self?.setNeedsLayout()
        }
    }

    /// Always a screen of free paper below the last line. Never during a
    /// stroke: a canvas that changes its size would drop it.
    private func updatePaper() {
        guard !tools.isWriting(on: canvas), bounds.width > 0 else { return }
        let drawing = canvas.drawing
        let screen = bounds.height / scale
        let end = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY
        canvas.setPaper(size: CGSize(width: paperWidth, height: end + screen), scale: scale)
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        tools.began(on: canvas)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        tools.ended()
        updatePaper()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        onChange(canvasView.drawing)
        updatePaper()
    }
}
