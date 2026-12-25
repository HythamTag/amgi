//
//  WritingBox.swift
//  Handwriting
//

package import PencilKit
package import SwiftUI
import UIKit

/// A small empty paper for one sign or one formula. A finger can write too.
package struct WritingBox: UIViewRepresentable {
    @Binding private var strokes: [PKStroke]
    private let colour: UIColor
    private let thickness: CGFloat

    package init(strokes: Binding<[PKStroke]>, colour: UIColor, thickness: CGFloat = 4) {
        _strokes = strokes
        self.colour = colour
        self.thickness = thickness
    }

    package func makeCoordinator() -> Writer { Writer(strokes: $strokes) }

    package func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: colour, width: thickness)
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        // The colours are for white paper, whatever the theme.
        canvas.overrideUserInterfaceStyle = .light
        canvas.accessibilityIdentifier = "handwriting.box"
        canvas.delegate = context.coordinator
        return canvas
    }

    /// Only an empty list comes from outside: "Write Again".
    package func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.strokes = $strokes
        if strokes.isEmpty, !canvas.drawing.strokes.isEmpty { canvas.drawing = PKDrawing() }
    }

    @MainActor
    package final class Writer: NSObject, PKCanvasViewDelegate {
        fileprivate var strokes: Binding<[PKStroke]>

        fileprivate init(strokes: Binding<[PKStroke]>) { self.strokes = strokes }

        package func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            let new = canvasView.drawing.strokes
            guard new.count != strokes.wrappedValue.count else { return }
            Task { strokes.wrappedValue = new }
        }
    }
}
