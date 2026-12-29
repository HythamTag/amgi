//
//  RubberTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// The eraser takes typed things too, and a line that the pencil lost for a
/// moment stays one.
@MainActor
@Suite("The eraser and lines in pieces", .serialized)
struct RubberTests {
    private let files: SubjectFiles
    private let subject: Subject

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "rubber-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func open(_ file: SubjectFile) -> DocumentModel { DocumentModel(file: file, folder: files.writing(on: file, of: subject)) }

    private func stroke(_ points: [CGPoint], at time: Date, step: TimeInterval = 0.004) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points.enumerated().map { number, point in
            PKStrokePoint(
                location: point, timeOffset: Double(number) * step, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }, creationDate: time))
    }

    private func row(_ from: CGFloat, _ to: CGFloat, y: CGFloat = 100) -> [CGPoint] {
        stride(from: from, through: to, by: 4).map { CGPoint(x: $0, y: y) }
    }

    // MARK: Its way

    @Test func itTouchesWhatItGoesOver() {
        let rubber = Rubber([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)], radius: 5)
        #expect(rubber.touches(CGRect(x: 40, y: 4, width: 10, height: 10)))
        #expect(!rubber.touches(CGRect(x: 40, y: 7, width: 10, height: 10)))
        #expect(rubber.touches([CGPoint(x: 50, y: 3)]))
        #expect(!rubber.touches([CGPoint(x: 50, y: 8)]))
        #expect(Rubber([CGPoint(x: 10, y: 10)], radius: 5).touches(CGRect(x: 12, y: 12, width: 4, height: 4)))
        // A long side has no point near it.
        #expect(rubber.crosses([CGPoint(x: 50, y: -200), CGPoint(x: 50, y: 200)]))
    }

    // MARK: Typed things

    @Test func aFormulaOnAPageGoes() throws {
        let model = open(try files.createNotebook("Notes", in: subject))
        let picture = FormulaPicture(data: Data("x".utf8), size: CGSize(width: 200, height: 40), depth: 8)
        try model.addFormula("x^2", picture: picture, at: PageSpot(page: 0, point: CGPoint(x: 400, y: 400)))
        let item = try #require(model.items(on: 0).first)
        let beside = Rubber([CGPoint(x: item.rect.maxX + 40, y: item.rect.midY)], radius: 6)
        model.rubOut(beside, on: 0, tookInk: false)
        #expect(model.items(on: 0).count == 1)
        model.rubOut(Rubber([CGPoint(x: item.rect.minX - 10, y: item.rect.midY), CGPoint(x: item.rect.midX, y: item.rect.midY)], radius: 6), on: 0, tookInk: false)
        #expect(model.items(on: 0).isEmpty)
    }

    @Test func onlyTheWordsBelowItGo() throws {
        let model = open(try files.createNotebook("Notes", in: subject))
        model.addWords("one two three", at: PageSpot(page: 0, point: CGPoint(x: 400, y: 400)))
        let item = try #require(model.items(on: 0).first), text = try #require(item.text), left = item.rect.minX + PageItem.padding
        let line = item.rect.minY + PageItem.padding + 10
        model.rubOut(Rubber([CGPoint(x: left + 3, y: line)], radius: 3), on: 0, tookInk: true)
        #expect(model.items(on: 0).first?.text?.plain == "two three")
        #expect(text.plain == "one two three")
    }

    @Test func anEmptyNoteGoesButNotBelowInk() throws {
        let model = open(try files.createNotebook("Notes", in: subject))
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 400, y: 400)))
        model.endTyping()
        let note = try #require(model.items(on: 0).first), rubber = Rubber([CGPoint(x: note.rect.midX, y: note.rect.midY)], radius: 6)
        model.rubOut(rubber, on: 0, tookInk: true)
        #expect(model.items(on: 0).count == 1, "the ink on it was meant")
        model.rubOut(rubber, on: 0, tookInk: false)
        #expect(model.items(on: 0).isEmpty)
    }

    @Test func whatAMapSaysGoesToo() throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map)
        map.pen.scale = 1
        map.change { map in
            var box = MapBox(title: "")
            box.parts = [MapPart(.formula(tex: "x^2", file: "f.pdf"), size: CGSize(width: 160, height: 40))]
            // Someone drew it, so it stays when it is empty again.
            box.room = CGSize(width: 320, height: 160)
            _ = map.add(box, under: map.middle.id)
        }
        let id = try #require(map.map.boxes.last?.id), rect = try #require(map.plan.rects[id])
        let place = try #require(map.artist.boxes[id]?.oneLiners.first?.place).offsetBy(dx: rect.minX, dy: rect.minY)
        let over = Rubber([CGPoint(x: place.minX + 20, y: place.midY), CGPoint(x: place.maxX - 20, y: place.midY)], radius: 6)
        #expect(map.pen.rubOut(over, isDone: false))
        #expect(map.map[id]?.parts.isEmpty == true)
        // Then the box itself, and never the middle of the map.
        let empty = try #require(map.plan.rects[id])
        #expect(map.pen.rubOut(Rubber([CGPoint(x: empty.midX, y: empty.midY)], radius: 6), isDone: false))
        #expect(map.map[id] == nil)
        let middle = try #require(map.plan.rects[map.map.middle.id])
        _ = map.pen.rubOut(Rubber([CGPoint(x: middle.minX + 4, y: middle.minY + 4)], radius: 3), isDone: false)
        #expect(map.map.boxes.count == 1)
    }

    // MARK: Pieces of a line

    @Test func aLostMomentIsNoEnd() {
        let end = CGPoint(x: 100, y: 100)
        #expect(PenCut.goesOn(from: end, at: 10, to: CGPoint(x: 130, y: 100), at: 10.02))
        #expect(!PenCut.goesOn(from: end, at: 10, to: CGPoint(x: 130, y: 100), at: 10.06), "a lifted pen")
        #expect(!PenCut.goesOn(from: end, at: 10, to: CGPoint(x: 220, y: 100), at: 10.02), "somewhere else")
    }

    @Test func thePiecesBecomeOneLine() throws {
        let now = Date.now, first = stroke(row(0, 80), at: now), second = stroke(row(90, 160), at: now.addingTimeInterval(0.08 + 0.02))
        let other = stroke(row(0, 60, y: 200), at: now.addingTimeInterval(1))
        let lines = PenCut.lines([first, second, other], scale: 1)
        #expect(lines.map(\.count) == [2, 1])
        let whole = PKStroke.joined(lines[0])
        #expect(whole.path.creationDate == first.path.creationDate)
        #expect(whole.path.count == first.path.count + second.path.count)
        #expect((whole.renderBounds.width - 163).magnitude < 6)
        // Its points go on in time.
        let times = whole.path.map(\.timeOffset)
        #expect(times == times.sorted())
    }

    @Test func oneLineIsOneUndo() {
        let history = PenHistory()
        history.groupsByEvent = false
        let paper = WordPaper(history)
        paper.set(["word"])
        paper.set(["word", "a"])
        paper.set(["word", "a", "b"])
        history.beginUndoGrouping()
        paper.keep()
        paper.words = ["word", "ab"]
        history.join(2, isUndone: { paper.words == ["word"] }, others: nil)
        history.endUndoGrouping()
        history.undo()
        #expect(paper.words == ["word"])
        history.undo()
        #expect(paper.words.isEmpty)
    }

    /// The paper has the scribble as a step of its own. One "Undo" takes both.
    @Test func undoAfterAScribbleTakesTheScribbleToo() {
        let history = PenHistory(), paper = WordPaper(history)
        history.groupsByEvent = false
        paper.set(["word"])
        paper.set(["word", "more"])
        // The scribble: nobody sees any more that it can be taken back.
        history.beginUndoGrouping()
        history.registerUndo(withTarget: paper) { _ in }
        history.endUndoGrouping()
        history.beginUndoGrouping()
        paper.keep()
        paper.words = ["more"]
        history.skipScribble { { true } }
        history.endUndoGrouping()
        history.undo()
        #expect(paper.words == ["word", "more"])
        history.undo()
        #expect(paper.words == ["word"], "The next one is not lost on something that is gone")
    }

    /// A step that does change something is not skipped.
    @Test func undoAfterAScribbleTakesNothingElse() {
        let history = PenHistory(), paper = WordPaper(history)
        history.groupsByEvent = false
        paper.set(["word"])
        history.beginUndoGrouping()
        paper.keep()
        paper.words = []
        history.skipScribble {
            let words = paper.words
            return { paper.words == words }
        }
        history.endUndoGrouping()
        history.undo()
        #expect(paper.words == ["word"])
        history.undo()
        #expect(paper.words.isEmpty)
    }

    // MARK: Questions

    @Test func noneOfTheseGivesTheInkBack() {
        let questions = FormulaQuestions()
        var isBack = false
        questions.ask(.init(strokes: [], formulas: ["a"], isThere: { true }, onPick: { _ in }, onNone: { isBack = true }))
        questions.pickNone()
        #expect(isBack)
        #expect(questions.question == nil)
    }

    // MARK: Beside a formula

    @Test func aFormulaStaysAtTheLeft() throws {
        var look = MapBoxLook(title: "", room: CGSize(width: 420, height: 120))
        look.parts = [MapPart(.formula(tex: "x+y", file: "f.pdf"), size: CGSize(width: 120, height: 30))]
        let small = MapBoxDrawing(look), place = try #require(small.oneLiners.first?.place)
        #expect(place.minX < 40)
        look.room = CGSize(width: 700, height: 120)
        let large = try #require(MapBoxDrawing(look).oneLiners.first?.place)
        #expect(large.origin == place.origin, "more room moves nothing")
    }
}

/// Words instead of strokes, with a way back after each.
@MainActor
private final class WordPaper {
    var words: [String] = []
    private let history: PenHistory

    init(_ history: PenHistory) { self.history = history }

    func set(_ new: [String]) {
        history.beginUndoGrouping()
        keep()
        history.endUndoGrouping()
        words = new
    }

    /// "Undo" brings back what is there now.
    func keep() {
        let old = words
        history.registerUndo(withTarget: self) { paper in MainActor.assumeIsolated { paper.set(old) } }
    }
}
