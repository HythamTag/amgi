//
//  PenWishTests.swift
//  AmgiAppTests
//

import Foundation
import PencilKit
import Testing
import UIKit
@testable import Handwriting

@MainActor
@Suite("Scribbles and clean shapes")
struct PenWishTests {
    private let tools: WritingTools
    private let canvas = PKCanvasView()
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "PenWishTests.\(UUID().uuidString)"))
        tools = WritingTools(defaults: defaults)
        canvas.tool = PKInkingTool(.pen, color: .black)
        tools.attach(canvas)
        canvas.tool = PKInkingTool(.pen, color: .black)
    }

    private func points(_ corners: [CGPoint]) -> [CGPoint] {
        var points: [CGPoint] = []
        for (from, to) in zip(corners, corners.dropFirst()) {
            for step in 0..<12 {
                let part = CGFloat(step) / 12
                points.append(CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            }
        }
        return points + corners.suffix(1)
    }

    private func stroke(_ points: [CGPoint], at time: Date = .now) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points.enumerated().map { number, point in
            PKStrokePoint(
                location: point, timeOffset: Double(number) * 0.001, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }, creationDate: time))
    }

    /// The pen draws one line, and the paper gets it a moment later.
    private func draw(_ points: [CGPoint], isHeld: Bool = false) async throws {
        let line = PenTrail.Line(points: points, isHeld: isHeld)
        if isHeld { tools.wishes.moved(on: canvas, line) }
        tools.wishes.ended(on: canvas, line)
        canvas.drawing.strokes.append(stroke(points))
        try await Task.sleep(for: .milliseconds(300))
    }

    private func bars(_ x: CGFloat) -> [PKStroke] {
        [0, 16, 32].map { stroke(points([CGPoint(x: x + $0, y: 100), CGPoint(x: x + $0, y: 140)]), at: .now.addingTimeInterval(-20)) }
    }

    private var scribble: [CGPoint] { points((0...8).map { CGPoint(x: 94 + CGFloat($0) * 6, y: $0.isMultiple(of: 2) ? 94 : 146) }) }

    private var circle: [CGPoint] {
        (0...60).map { step in
            let angle = CGFloat(step) / 60 * 2 * CGFloat.pi
            let wide = 80 + 5 * sin(angle * 3)
            return CGPoint(x: 300 + cos(angle) * wide, y: 300 + sin(angle) * wide)
        }
    }

    @Test func aScribbleTakesTheInkBelowItAndNothingElse() async throws {
        canvas.drawing = PKDrawing(strokes: bars(100) + bars(300))
        try await draw(scribble)
        #expect(canvas.drawing.strokes.count == 3)
        #expect(canvas.drawing.strokes.allSatisfy { $0.renderBounds.minX > 280 })
    }

    @Test func aScribbleOverNothingIsInk() async throws {
        canvas.drawing = PKDrawing(strokes: bars(300))
        try await draw(scribble)
        #expect(canvas.drawing.strokes.count == 4)
    }

    @Test func itCanBeTurnedOff() async throws {
        defaults.set(false, forKey: WritingTools.Keys.crossesOut)
        defaults.set(false, forKey: WritingTools.Keys.cleansShapes)
        canvas.drawing = PKDrawing(strokes: bars(100))
        try await draw(scribble)
        #expect(canvas.drawing.strokes.count == 4)
        try await draw(circle, isHeld: true)
        #expect(canvas.drawing.strokes.count == 5)
        #expect(canvas.drawing.strokes.last?.path.count == circle.count)
    }

    @Test func aSingleStrokeArrowKeepsItsTipAndBothWings() throws {
        let tail = CGPoint(x: 0, y: 0), tip = CGPoint(x: 100, y: 0)
        let corners = [tail, tip, CGPoint(x: 78, y: -15), tip, CGPoint(x: 80, y: 13)]
        let shape = try #require(CleanShape(points(corners)))
        guard case .arrow(let start, let end, let one, let two) = shape else {
            Issue.record("Expected an arrow")
            return
        }
        #expect(start.x < 5 && end.x > 95 && abs(start.y - end.y) < 1)
        #expect(one.y * two.y < 0)
    }

    @Test func aPenThatStandsStillMakesACleanCircle() async throws {
        try await draw(circle)
        let rough = try #require(canvas.drawing.strokes.first)
        #expect(rough.path.count == circle.count)
        canvas.drawing = PKDrawing()
        try await draw(circle, isHeld: true)
        #expect(canvas.drawing.strokes.count == 1)
        let clean = try #require(canvas.drawing.strokes.first)
        let points: [CGPoint] = clean.path.map(\.location)
        let across: [CGFloat] = points.map(\.x).sorted(), down: [CGFloat] = points.map(\.y).sorted()
        let left: CGFloat = across.first ?? 0, right: CGFloat = across.last ?? 0
        let top: CGFloat = down.first ?? 0, bottom: CGFloat = down.last ?? 0
        let middle = CGPoint(x: (left + right) / 2, y: (top + bottom) / 2)
        #expect(hypot(middle.x - 300, middle.y - 300) < 8)
        let away: [CGFloat] = points.map { hypot($0.x - middle.x, $0.y - middle.y) }
        let most: CGFloat = away.max() ?? 0, least: CGFloat = away.min() ?? 0
        #expect(most - least < 3, "all of it is as far from the middle")
        #expect((most - 80).magnitude < 8)
        #expect(clean.ink.color == rough.ink.color)
    }

    /// People rest in the middle of a word.
    @Test func aLetterStaysAsItWasWritten() async throws {
        let small = circle.map { CGPoint(x: $0.x / 5, y: $0.y / 5) }
        try await draw(small, isHeld: true)
        #expect(canvas.drawing.strokes.count == 1)
        #expect(canvas.drawing.strokes.first?.path.count == small.count)
    }

    /// A paper that knows more than ink has the first word.
    @Test func aPaperCanTakeTheWishItself() async throws {
        let paper = WishPaper()
        paper.tool = PKInkingTool(.pen, color: .black)
        tools.attach(paper)
        paper.tool = PKInkingTool(.pen, color: .black)
        paper.drawing = PKDrawing(strokes: bars(100) + [stroke(scribble)])
        tools.wishes.ended(on: paper, PenTrail.Line(points: scribble))
        try await Task.sleep(for: .milliseconds(300))
        #expect(paper.gone == 4)
        #expect(paper.drawing.strokes.count == 4)
    }
}

private final class WishPaper: PKCanvasView, TakesPenWishes {
    var gone = 0
    var onWish: ((PenWish) -> Bool)? { { [weak self] in self?.gone = $0.gone.count; return true } }
    var onScratch: ((Scribble, _ ink: [PKStroke]) -> [Doomed])? { nil }
    var hasBoxes: Bool { false }
    var onTrail: (([CGPoint]?) -> Void)? { nil }
    var onErase: ((_ rubber: Rubber?, _ isEnd: Bool) -> Void)? { nil }
}
