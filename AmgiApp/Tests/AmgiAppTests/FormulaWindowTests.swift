//
//  FormulaWindowTests.swift
//  AmgiAppTests
//

@testable import BrowseFeature
import CoreGraphics
import Foundation
@testable import Handwriting
import PencilKit
@testable import SubjectsFeature
import Testing
import UIKit

/// The window for a formula: paper that grows, and writing that comes back.
@Suite("The window for a formula", .serialized)
@MainActor
struct FormulaWindowTests {
    private func line(from start: CGPoint, to end: CGPoint, ink: PKInk.InkType = .pen) -> PKStroke {
        let points = (0...20).map { step in
            let part = CGFloat(step) / 20
            return PKStrokePoint(
                location: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part), timeOffset: Double(step) * 0.01,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        return PKStroke(ink: PKInk(ink, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: start.x * 1000 + start.y)))
    }

    @Test func thePaperGoesOnToTheRightAndBelow() throws {
        let defaults = try #require(UserDefaults(suiteName: "window-\(UUID().uuidString)"))
        var written: PKDrawing?
        let view = OpenPaperView(ink: PKDrawing(), tools: WritingTools(defaults: defaults)) { written = $0 }
        view.frame = CGRect(x: 0, y: 0, width: 600, height: 300)
        view.layoutIfNeeded()
        #expect(view.canvas.contentSize == CGSize(width: 900, height: 450), "There is always more than what is on screen")
        view.canvas.drawing = PKDrawing(strokes: [line(from: CGPoint(x: 20, y: 40), to: CGPoint(x: 880, y: 400))])
        view.canvasViewDrawingDidChange(view.canvas)
        #expect(written?.strokes.count == 1)
        #expect(view.canvas.contentSize.width > 1150 && view.canvas.contentSize.height > 540)
        // Rubbed out, and the paper is small again.
        view.canvas.drawing = PKDrawing()
        view.canvasViewDrawingDidChange(view.canvas)
        #expect(view.canvas.contentSize == CGSize(width: 900, height: 450))
    }

    /// What is on screen never goes away below the fingers.
    @Test func thePaperStaysWhereSomeoneLooks() {
        let size = OpenPaperView.size(around: .null, seen: CGRect(x: 500, y: 0, width: 600, height: 300))
        #expect(size == CGSize(width: 1400, height: 450))
    }

    @Test func writingFromElsewhereStartsAtTheTop() {
        let ink = OpenPaperView.placed(PKDrawing(strokes: [line(from: CGPoint(x: 700, y: 900), to: CGPoint(x: 800, y: 950))]))
        #expect(abs(ink.bounds.minX - 24) < 1 && abs(ink.bounds.minY - 24) < 1)
    }

    /// A highlighter writes nothing that can be read.
    @Test func thePaperNeverStartsWithTheHighlighter() throws {
        let defaults = try #require(UserDefaults(suiteName: "window-\(UUID().uuidString)"))
        let tools = WritingTools(defaults: defaults), marker = try #require(tools.box.pens.first { $0.kind == .marker })
        for held in [PenBox.Held.pen(marker.id), .eraser, .lasso] {
            tools.box.hold(held)
            tools.takeWritingPen()
            guard case .pen(let id) = tools.box.held else { Issue.record("No pen in the hand"); continue }
            #expect(tools.box.pen(id)?.kind != .marker)
        }
    }

    @Test func rubbingOutEverythingEmptiesTheFormula() async {
        let writing = FormulaWriting(tex: "")
        #expect(!writing.isWaiting)
        writing.changed(to: PKDrawing(strokes: [line(from: .zero, to: CGPoint(x: 90, y: 0))]))
        // "Done" waits for this, or the last sign would be missing.
        #expect(writing.isWaiting)
        writing.changed(to: PKDrawing())
        #expect(await writing.read() == "")
        #expect(!writing.isWaiting && writing.line == nil)
        #expect(await writing.read() == nil, "Nothing happened since then")
    }

    @Test func theWritingComesBack() throws {
        let folder = URL.temporaryDirectory.appending(path: "window-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WrittenFormulas(folder: folder, most: 3)
        #expect(store.ink(of: "x^2") == nil)
        try store.keep(PKDrawing(strokes: [line(from: .zero, to: CGPoint(x: 90, y: 0))]), as: "x^2 + 1")
        #expect(store.ink(of: "x^2+1")?.strokes.count == 1, "Spaces in LaTeX change nothing")
        #expect(store.ink(of: "x^2-1") == nil && store.ink(of: " ") == nil)
        // An empty paper replaces nothing.
        try store.keep(PKDrawing(), as: "x^2 + 1")
        #expect(store.ink(of: "x^2+1") != nil)
        for number in 0..<5 { try store.keep(PKDrawing(strokes: [line(from: .zero, to: CGPoint(x: 90, y: 0))]), as: "y_\(number)") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
        #expect(store.ink(of: "y_4") != nil)
    }

    @Test func aFormulaWithItsWritingOpensOnThePaper() {
        let ink = PKDrawing(strokes: [line(from: .zero, to: CGPoint(x: 90, y: 0))])
        #expect(FormulaWriting(tex: "a-\(UUID().uuidString)", ink: ink).way == .hand)
        #expect(FormulaWriting(tex: "a-\(UUID().uuidString)").way == .keys)
    }
}
