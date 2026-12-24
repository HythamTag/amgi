//
//  PaperCanvas.swift
//  SubjectsFeature
//

import PencilKit
import SwiftUI
import Theme
import UIKit

enum PaperPattern: String, CaseIterable, Identifiable {
    case plain, lines, grid

    var id: String { rawValue }

    var label: String {
        switch self {
        case .plain: L("Plain")
        case .lines: L("Lined")
        case .grid: L("Grid")
        }
    }

    static let spacing: CGFloat = 36
}

/// Paper without an end: it grows while someone writes on it.
struct PaperCanvas: UIViewRepresentable {
    /// Read once. Give the view another `id` to show other ink.
    let drawing: PKDrawing
    let tools: WritingTools
    /// How wide the paper is, whatever the size of the view.
    var width: CGFloat = 1000
    var pattern: PaperPattern = .plain
    let onChange: (PKDrawing) -> Void

    func makeUIView(context: Context) -> PaperCanvasContainer {
        PaperCanvasContainer(drawing: drawing, tools: tools, width: width, pattern: pattern, onChange: onChange)
    }

    func updateUIView(_ view: PaperCanvasContainer, context: Context) {
        view.onChange = onChange
        view.pattern = pattern
    }
}

final class PaperCanvasContainer: UIView, PKCanvasViewDelegate {
    let canvas = PaperCanvasView()
    var onChange: (PKDrawing) -> Void
    var pattern: PaperPattern {
        didSet { if pattern != oldValue { drawPattern() } }
    }

    private let tools: WritingTools
    private let paperWidth: CGFloat
    private let patternView = UIView()
    private var isWriting = false
    private var isLoading = true

    private var scale: CGFloat { max(bounds.width, 1) / paperWidth }

    init(
        drawing: PKDrawing, tools: WritingTools, width: CGFloat, pattern: PaperPattern,
        onChange: @escaping (PKDrawing) -> Void
    ) {
        self.tools = tools
        self.pattern = pattern
        self.onChange = onChange
        paperWidth = width
        super.init(frame: .zero)
        backgroundColor = .white
        canvas.alwaysBounceVertical = true
        canvas.contentInset.bottom = WritingTools.paletteHeight
        canvas.accessibilityIdentifier = "subjects.paper"
        patternView.isUserInteractionEnabled = false
        canvas.insertSubview(patternView, at: 0)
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
        guard canvas.window != nil else { return }
        tools.activate(canvas)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, canvas.frame != bounds else { return }
        let top = canvas.contentOffset.y / max(canvas.zoomScale, 0.01)
        canvas.frame = bounds
        updatePaper()
        canvas.contentOffset = CGPoint(x: 0, y: max(top * scale, 0))
        drawPattern()
    }

    /// Always a screen of free paper below the last line. Never during a
    /// stroke: a canvas that changes its size would drop it.
    private func updatePaper() {
        guard !isWriting, bounds.width > 0 else { return }
        let drawing = canvas.drawing
        let screen = bounds.height / scale
        let end = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY
        canvas.setPaper(size: CGSize(width: paperWidth, height: end + screen), scale: scale)
        patternView.frame = CGRect(origin: .zero, size: canvas.contentSize)
    }

    private func drawPattern() {
        guard pattern != .plain, bounds.width > 0 else {
            patternView.backgroundColor = .clear
            return
        }
        let side = max((PaperPattern.spacing * scale).rounded(), 4)
        let tile = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor.systemBlue.withAlphaComponent(0.22).setFill()
            context.fill(CGRect(x: 0, y: side - 1, width: side, height: 1))
            if pattern == .grid { context.fill(CGRect(x: side - 1, y: 0, width: 1, height: side)) }
        }
        patternView.backgroundColor = UIColor(patternImage: tile)
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        isWriting = true
        tools.isWriting = true
        tools.activate(canvas)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        isWriting = false
        tools.isWriting = false
        updatePaper()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        onChange(canvasView.drawing)
        updatePaper()
    }
}
