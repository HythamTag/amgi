//
//  PenCareTests.swift
//  AmgiAppTests
//

import Foundation
import PencilKit
import Testing
import UIKit
@testable import Handwriting

@MainActor
@Suite("The end of every line")
struct PenCareTests {
    /// Papers with a line that begins and ends when the test wants it to.
    @MainActor
    private final class Lines {
        private var papers: Set<ObjectIdentifier> = []
        func isInLine(_ canvas: PKCanvasView) -> Bool { papers.contains(ObjectIdentifier(canvas)) }
        func begin(_ canvas: PKCanvasView) { papers.insert(ObjectIdentifier(canvas)) }
        func end(_ canvas: PKCanvasView) { papers.remove(ObjectIdentifier(canvas)) }

        func watch(_ care: PenCare) {
            care.isInLine = { [weak self] in self?.isInLine($0) == true }
            care.letGo = { [weak self] in self?.end($0) }
        }
    }

    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: "PenCareTests.\(UUID().uuidString)")) }

    /// PencilKit loses the end of a line that gets a new pen on the way.
    @Test func noNewPenInTheMiddleOfALine() async throws {
        let box = PenBox(defaults: try defaults()), lines = Lines(), used = PKCanvasView(), other = PKCanvasView()
        box.isInLine = { lines.isInLine($0) }
        box.attach(used)
        box.attach(other)
        lines.begin(used)
        var pen = box.pens[0]
        pen.width = 9
        box.change(pen)
        #expect((used.tool as? PKInkingTool)?.width == 3)
        #expect((other.tool as? PKInkingTool)?.width == 9)
        box.hold(.eraser)
        try await Task.sleep(for: .milliseconds(150))
        #expect(used.tool is PKInkingTool)
        #expect(other.tool is PKEraserTool)
        lines.end(used)
        try await Task.sleep(for: .milliseconds(200))
        #expect(used.tool is PKEraserTool)
    }

    @Test func aPageWhoseLineNeverEndsIsSetFree() async throws {
        let care = PenCare(), lines = Lines(), canvas = PKCanvasView()
        lines.watch(care)
        var isUp = false, freed = 0
        care.onFree = { _ in freed += 1 }
        lines.begin(canvas)
        care.began(on: canvas) { isUp }
        try await Task.sleep(for: .milliseconds(400))
        // Someone draws a long line.
        #expect(freed == 0)
        #expect(lines.isInLine(canvas))
        isUp = true
        try await Task.sleep(for: .milliseconds(600))
        #expect(freed == 1)
        #expect(!lines.isInLine(canvas))
        withExtendedLifetime(care) {}
    }

    @Test func aLineThatEndsIsLeftAlone() async throws {
        let care = PenCare(), lines = Lines(), canvas = PKCanvasView()
        lines.watch(care)
        var isUp = false, freed = 0
        care.onFree = { _ in freed += 1 }
        for _ in 0..<3 {
            isUp = false
            lines.begin(canvas)
            care.began(on: canvas) { isUp }
            try await Task.sleep(for: .milliseconds(90))
            isUp = true
            lines.end(canvas)
            try await Task.sleep(for: .milliseconds(90))
        }
        #expect(freed == 0)
        withExtendedLifetime(care) {}
    }

    /// Fast writing goes on before anyone has looked.
    @Test func theNextLineFreesThePageToo() {
        let care = PenCare(), lines = Lines(), canvas = PKCanvasView()
        lines.watch(care)
        var freed = 0
        care.onFree = { _ in freed += 1 }
        lines.begin(canvas)
        care.began(on: canvas) { true }
        care.began(on: canvas) { false }
        #expect(freed == 1)
        #expect(!lines.isInLine(canvas))
    }

    @Test func theLostLineComesBackOnce() async throws {
        let tools = WritingTools(defaults: try defaults()), lines = Lines(), canvas = PaperCanvasView(frame: .zero)
        lines.watch(tools.wishes.care)
        tools.attach(canvas)
        canvas.tool = PKInkingTool(.pen, color: .red, width: 5)
        let points = (0..<40).map { CGPoint(x: 100 + CGFloat($0) * 4, y: 100 + CGFloat($0 % 7) * 9) }
        lines.begin(canvas)
        tools.wishes.care.began(on: canvas) { true }
        tools.wishes.ended(on: canvas, PenTrail.Line(points: points, start: .now.addingTimeInterval(-0.4)))
        try await Task.sleep(for: .milliseconds(900))
        #expect(!lines.isInLine(canvas))
        #expect(canvas.drawing.strokes.count == 1)
        let line = try #require(canvas.drawing.strokes.first)
        #expect(line.ink.inkType == .pen)
        #expect((line.renderBounds.minX - 100).magnitude < 12)
        #expect((line.renderBounds.maxX - 256).magnitude < 12)
        canvas.undoManager?.undo()
        #expect(canvas.drawing.strokes.isEmpty)
    }
}
