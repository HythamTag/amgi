//
//  OpenPaper.swift
//  Handwriting
//

package import PencilKit
package import SwiftUI
import Theme
package import UIKit

/// White paper that grows to the right and down while someone writes on it. A
/// finger moves it, and every pen of the bar works on it.
package struct OpenPaper: UIViewRepresentable {
    /// Read once. Give the view another `id` to show other ink.
    private let ink: PKDrawing
    private let tools: WritingTools
    private let onChange: (PKDrawing) -> Void

    package init(ink: PKDrawing, tools: WritingTools, onChange: @escaping (PKDrawing) -> Void) {
        self.ink = ink
        self.tools = tools
        self.onChange = onChange
    }

    package func makeUIView(context: Context) -> OpenPaperView { OpenPaperView(ink: ink, tools: tools, onChange: onChange) }

    package func updateUIView(_ view: OpenPaperView, context: Context) { view.onChange = onChange }
}

package final class OpenPaperView: UIView, PKCanvasViewDelegate {
    package let canvas = PaperCanvasView(frame: .zero)
    fileprivate var onChange: (PKDrawing) -> Void

    private let tools: WritingTools
    private var isLoading = true
    private var waitsForPen = false
    private lazy var pencil = PencilGuard(paper: self)

    package init(ink: PKDrawing, tools: WritingTools, onChange: @escaping (PKDrawing) -> Void) {
        self.tools = tools
        self.onChange = onChange
        super.init(frame: .zero)
        backgroundColor = PaperTint.white.color
        canvas.accessibilityIdentifier = "handwriting.paper"
        addSubview(canvas)
        canvas.delegate = self
        canvas.load(Self.placed(ink))
        isLoading = false
        canvas.onWindowChange = { [weak self] in self?.activate() }
        tools.attach(canvas)
    }

    @available(*, unavailable)
    package required init?(coder: NSCoder) { nil }

    /// Writing from another place starts at the upper left.
    static func placed(_ ink: PKDrawing) -> PKDrawing {
        guard !ink.strokes.isEmpty else { return ink }
        let area = ink.bounds
        return ink.transformed(using: CGAffineTransform(translationX: 24 - area.minX, y: 24 - area.minY))
    }

    /// Half a screen of free paper on the right and below: of the writing, and
    /// of what is on screen.
    package static func size(around ink: CGRect, seen: CGRect) -> CGSize {
        let end = ink.isNull || ink.isInfinite ? .zero : CGPoint(x: ink.maxX, y: ink.maxY)
        return CGSize(width: max(end.x, seen.maxX) + seen.width / 2, height: max(end.y, seen.maxY) + seen.height / 2)
    }

    private func activate() {
        guard canvas.window != nil else { return pencil.release() }
        pencil.hold()
        tools.activate(canvas)
        Task { [tools] in tools.takeWritingPen() }
    }

    override package func layoutSubviews() {
        super.layoutSubviews()
        // The sheet can come around it later.
        if window != nil { pencil.hold() }
        guard bounds.width > 0, canvas.frame != bounds else { return }
        // A canvas that changes its size would drop the line under the pen.
        guard !tools.isWriting(on: canvas) else { return layoutAfterThisLine() }
        canvas.frame = bounds
        updatePaper()
    }

    private func layoutAfterThisLine() {
        guard !waitsForPen else { return }
        waitsForPen = true
        Task { [weak self, tools] in
            await tools.rests(share: 0)
            self?.waitsForPen = false
            self?.setNeedsLayout()
        }
    }

    /// Never during a stroke, for the same reason.
    private func updatePaper() {
        guard !tools.isWriting(on: canvas), bounds.width > 0 else { return }
        let old = canvas.contentSize
        canvas.setPaper(size: Self.size(around: canvas.drawing.bounds, seen: CGRect(origin: canvas.contentOffset, size: bounds.size)), scale: 1)
        // It shows that there is more now, and where.
        if old.width > 0, canvas.contentSize.width > old.width + 1 || canvas.contentSize.height > old.height + 1 { canvas.flashScrollIndicators() }
    }

    package func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        tools.began(on: canvas)
    }

    package func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        tools.ended()
        updatePaper()
    }

    package func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        onChange(canvasView.drawing)
        updatePaper()
    }
}
