//
//  PickTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Foundation
import PencilKit
import SwiftUI
import Testing
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// Handwriting in the hand: which lines come along, and what happens to them.
@MainActor
@Suite("Handwriting in the hand", .serialized)
struct PickTests {
    private let model: DocumentModel
    private let key: InkKey
    private let undo = UndoManager()

    init() throws {
        let files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "pick-\(UUID().uuidString)", directoryHint: .isDirectory))
        let subject = try files.create("Robots"), file = try files.createNotebook("Notes", in: subject)
        model = DocumentModel(file: file, folder: files.writing(on: file, of: subject))
        key = model.key(of: 0)
        undo.groupsByEvent = false
        model.history = { [undo] _ in undo }
    }

    private func stroke(_ points: [CGPoint], number: Int, ink: PKInk.InkType = .pen) -> PKStroke {
        PKStroke(ink: PKInk(ink, color: .black), path: PKStrokePath(controlPoints: points.enumerated().map { place, point in
            PKStrokePoint(
                location: point, timeOffset: Double(place) * 0.05, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }, creationDate: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(number))))
    }

    /// Two words on one line, and another word far below.
    private func write() -> (hello: Set<Int>, team: Set<Int>, name: Set<Int>) {
        let hello = Capitals.lines("HELL", at: CGPoint(x: 100, y: 200), height: 30)
        let team = Capitals.lines("TEAM", at: CGPoint(x: 260, y: 200), height: 30)
        let name = Capitals.lines("NAME", at: CGPoint(x: 100, y: 600), height: 30)
        let all = hello + team + name
        model.record(PKDrawing(strokes: all.enumerated().map { stroke($1, number: $0) }), for: key)
        let first = hello.count, second = first + team.count
        return (Set(0..<first), Set(first..<second), Set(second..<all.count))
    }

    /// Block letters with their real height, for measuring a baseline.
    private func blockLetters(_ text: String, at corner: CGPoint, height: CGFloat) -> [[CGPoint]] {
        let shapes: [Character: [[(CGFloat, CGFloat)]]] = [
            "H": [[(0, 0), (0, 1)], [(0.7, 0), (0.7, 1)], [(0, 0.5), (0.7, 0.5)]],
            "E": [[(0, 0), (0, 1)], [(0, 0), (0.6, 0)], [(0, 0.5), (0.5, 0.5)], [(0, 1), (0.6, 1)]],
            "L": [[(0, 0), (0, 1), (0.6, 1)]],
            "T": [[(0, 0), (0.7, 0)], [(0.35, 0), (0.35, 1)]],
            "I": [[(0.1, 0), (0.1, 1)]],
            "M": [[(0, 1), (0, 0), (0.4, 0.6), (0.8, 0), (0.8, 1)]],
            "A": [[(0, 1), (0.35, 0), (0.7, 1)], [(0.15, 0.65), (0.55, 0.65)]],
            "N": [[(0, 1), (0, 0), (0.7, 1), (0.7, 0)]],
        ]
        var x = corner.x, lines: [[CGPoint]] = []
        for letter in text {
            for shape in shapes[letter] ?? [] {
                lines.append(shape.map { CGPoint(x: x + $0.0 * height * 0.8, y: corner.y + $0.1 * height) })
            }
            x += letter == " " ? height * 0.5 : height * 0.85
        }
        return lines
    }

    /// A tall letter, a short letter or one with a tail, on a baseline.
    private func letter(_ kind: Character, x: CGFloat, baseline: CGFloat, number: Int, width: CGFloat = 10) -> PKStroke {
        let points: [CGPoint]
        switch kind {
        case "h": points = [CGPoint(x: x, y: baseline - 24), CGPoint(x: x, y: baseline)]
        case "o": points = [CGPoint(x: x, y: baseline - 12), CGPoint(x: x + width, y: baseline)]
        default: points = [CGPoint(x: x, y: baseline - 12), CGPoint(x: x + width / 2, y: baseline + 10), CGPoint(x: x + width, y: baseline - 1)]
        }
        return stroke(points, number: number)
    }

    private func load(_ ink: Set<Int>, _ items: Set<UUID> = []) -> ItemLoad {
        var load = ItemLoad()
        load.ink = ink
        load.items = items
        return load
    }

    private func inOneStep(_ change: () -> Void) {
        undo.beginUndoGrouping()
        change()
        undo.endUndoGrouping()
    }

    private var rects: [CGRect] { model.drawing(for: key).strokes.map(\.renderBounds) }

    /// How far the points of a line stray from the straight chord of its ends.
    private func spread(_ points: [CGPoint]) -> CGFloat {
        guard let a = points.first, let b = points.last else { return 0 }
        let dx = b.x - a.x, dy = b.y - a.y, length = hypot(dx, dy)
        guard length > 0 else { return 0 }
        var widest: CGFloat = 0
        for point in points {
            widest = max(widest, abs(dx * (point.y - a.y) - dy * (point.x - a.x)) / length)
        }
        return widest
    }

    @Test func anAlreadyAlignedBaselineCanStillBeStraightened() throws {
        let centers: [CGFloat] = [100, 128, 156], baselines: [CGFloat] = [24, 28, 32]
        let strokes = centers.indices.map { number in
            let one = stroke(
                [CGPoint(x: centers[number] - 5, y: 8), CGPoint(x: centers[number] + 5, y: 20)],
                number: number
            )
            return one.moved(by: CGAffineTransform(translationX: 0, y: baselines[number] - one.renderBounds.maxY))
        }
        let alignment = try #require(WritingGuide.alignment(in: strokes, around: strokes.count - 1))
        #expect(abs(alignment.offset) < 0.5)
        #expect(abs(alignment.tilt) > 0.01)
        #expect(WritingGuide.shouldApply(alignment))
        let moved = WritingGuide.applying(alignment, to: strokes).map(\.renderBounds)
        #expect(moved.allSatisfy { abs($0.maxY - moved[1].maxY) < 0.01 })
    }

    // MARK: Below the finger

    @Test func aTapPicksJustTheOutlineAroundOneEquation() throws {
        func box(_ x: CGFloat, _ width: CGFloat) throws -> InkStroke {
            try #require(InkStroke(points: [
                CGPoint(x: x, y: 430), CGPoint(x: x + width, y: 430),
                CGPoint(x: x + width, y: 486), CGPoint(x: x, y: 486), CGPoint(x: x, y: 430)
            ]))
        }
        let first = try box(98, 274), second = try box(423, 370)
        let letters = [110, 142, 175, 213, 280, 312, 345, 440, 470, 530, 675, 740, 825].compactMap { x in
            InkStroke(points: [CGPoint(x: x, y: 444), CGPoint(x: x + 12, y: 473)])
        }
        let equals = [453, 461].compactMap { y in InkStroke(points: [CGPoint(x: 240, y: y), CGPoint(x: 260, y: y)]) }
        let ink = [first, second] + letters + equals
        func picked(_ x: CGFloat, _ y: CGFloat) -> Set<Int> {
            Set(InkPick.piece(at: CGPoint(x: x, y: y), in: ink, reach: 14).indices)
        }
        #expect(picked(220, 430) == [0])
        #expect(picked(371, 463) == [0])
        #expect(picked(603, 485) == [1])
        #expect(picked(691, 430) == [1])
        let formula = picked(250, 453)
        #expect(formula.contains(2) && formula.contains(8))
        #expect(formula.allSatisfy { ink[$0].bounds.midX < 372 && $0 >= 2 })
        #expect(picked(397, 456).isEmpty)
    }

    @Test func narrowFramesKeepTheirOwnHitAreaAfterResizing() throws {
        for width in [72, 145, 300, 460] as [CGFloat] {
            let frame = try #require(InkStroke(points: [
                CGPoint(x: -30, y: 120), CGPoint(x: width - 30, y: 120),
                CGPoint(x: width - 30, y: 142), CGPoint(x: -30, y: 142), CGPoint(x: -30, y: 120)
            ]))
            let underline = try #require(InkStroke(points: [CGPoint(x: -30, y: 149), CGPoint(x: width, y: 149)]))
            let ink = [frame, underline]
            #expect(InkPick.piece(at: CGPoint(x: 0, y: 142), in: ink, reach: 8).indices == [0])
            #expect(InkPick.piece(at: CGPoint(x: 0, y: 149), in: ink, reach: 8).indices == [1])
            #expect(InkPick.piece(at: CGPoint(x: 0, y: 131), in: ink, reach: 8).indices == [0])
            #expect(InkPick.piece(at: CGPoint(x: 0, y: 108), in: ink, reach: 8).indices.isEmpty)
        }
    }

    @Test func fourSidesResizeTogetherWithoutTakingTheWriting() throws {
        let corners = [
            CGPoint(x: 100, y: 430), CGPoint(x: 374, y: 430), CGPoint(x: 374, y: 487),
            CGPoint(x: 100, y: 487), CGPoint(x: 100, y: 430)
        ]
        let sides = zip(corners, corners.dropFirst()).compactMap { start, end in
            InkStroke(points: (0...40).map { i in
                let t = CGFloat(i) / 40
                return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            })
        }
        let letter = try #require(InkStroke(points: [CGPoint(x: 140, y: 441), CGPoint(x: 140, y: 468)]))
        let ink = [letter] + sides
        for side in sides {
            let hit = InkPick.piece(at: side.points[20], in: ink, reach: 14)
            #expect(hit.isFrame && hit.indices == [1, 2, 3, 4])
        }
        #expect(InkPick.piece(at: CGPoint(x: 140, y: 452), in: ink, reach: 14).indices == [0])
        let open = Array(ink.dropLast())
        #expect(!InkPick.piece(at: CGPoint(x: 144, y: 430), in: open, reach: 14).isFrame)
    }

    @Test func nestedFramesAndCrossingInkHaveSeparateTargets() throws {
        func box(_ margin: CGFloat) throws -> InkStroke {
            let rect = CGRect(x: 0, y: 0, width: 320, height: 160).insetBy(dx: margin, dy: margin)
            return try #require(InkStroke(points: [
                rect.origin, CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY), rect.origin
            ]))
        }
        let line = try #require(InkStroke(points: [CGPoint(x: 96, y: 30), CGPoint(x: 96, y: 93)]))
        let ink = [try box(0), try box(40), line]
        #expect(InkPick.piece(at: CGPoint(x: 96, y: 40), in: ink, reach: 14).indices == [1])
        #expect(InkPick.piece(at: CGPoint(x: 96, y: 56), in: ink, reach: 14).indices == [2])
        #expect(InkPick.piece(at: CGPoint(x: 160, y: 80), in: ink, reach: 14).indices == [1])
        #expect(InkPick.piece(at: CGPoint(x: 160, y: 15), in: ink, reach: 14).indices == [0])
    }

    @Test func resizingAnOutlineLeavesTheFormulaAndNeighbourAlone() throws {
        let frame = stroke([
            CGPoint(x: 100, y: 180), CGPoint(x: 100, y: 180), CGPoint(x: 100, y: 180),
            CGPoint(x: 380, y: 180), CGPoint(x: 380, y: 180), CGPoint(x: 380, y: 180),
            CGPoint(x: 380, y: 235), CGPoint(x: 380, y: 235), CGPoint(x: 380, y: 235),
            CGPoint(x: 100, y: 235), CGPoint(x: 100, y: 235), CGPoint(x: 100, y: 235),
            CGPoint(x: 100, y: 180)
        ], number: 400)
        let content = Capitals.lines("TEAM", at: CGPoint(x: 130, y: 192), height: 30)
        let neighbours = Capitals.lines("TEAM", at: CGPoint(x: 400, y: 192), height: 30)
        let ink = [frame] + (content + neighbours).enumerated().map { stroke($1, number: $0) }
        model.record(PKDrawing(strokes: ink), for: key)
        let before = model.drawing(for: key)
        let indices = model.writing(at: CGPoint(x: 254, y: 180), on: 0, reach: 14)
        try #require(indices == [0])
        model.pick(load(indices), on: 0)
        let picked = try #require(model.picked)
        #expect(picked.rect.maxX < 400)
        inOneStep { model.move(picked, by: CGAffineTransform(scaleX: 1.2, y: 1.1)) }
        let after = model.drawing(for: key).strokes
        #expect(after[0].renderBounds.width > before.strokes[0].renderBounds.width)
        #expect(after.dropFirst().map(\.mark) == before.strokes.dropFirst().map(\.mark))
        undo.undo()
        #expect(model.drawing(for: key).strokes.map(\.mark) == before.strokes.map(\.mark))
    }

    @Test func aWordLiftsAlone() {
        let words = write()
        #expect(model.writing(at: CGPoint(x: 100, y: 215), on: 0, reach: 14) == words.hello)
        #expect(model.writing(at: CGPoint(x: 272, y: 215), on: 0, reach: 14) == words.team)
        #expect(model.writing(at: CGPoint(x: 100, y: 615), on: 0, reach: 14) == words.name)
        #expect(model.writing(at: CGPoint(x: 500, y: 400), on: 0, reach: 14).isEmpty)
    }

    @Test func aFormulaLiftsWhole() {
        let lines = Capitals.lines("L", at: CGPoint(x: 100, y: 200), height: 30)
            + [[CGPoint(x: 150, y: 212), CGPoint(x: 168, y: 212)], [CGPoint(x: 150, y: 220), CGPoint(x: 168, y: 220)]]
            + Capitals.lines("AT", at: CGPoint(x: 200, y: 200), height: 30)
        model.record(PKDrawing(strokes: lines.enumerated().map { stroke($1, number: $0) }), for: key)
        for x in [100, 160, 214] as [CGFloat] {
            #expect(model.writing(at: CGPoint(x: x, y: 214), on: 0, reach: 20).count == lines.count, "at \(x)")
        }
    }

    @Test func aBoxTakesWhatItEncloses() {
        let words = write(), finder = AreaFinder(strokes: model.drawing(for: key).strokes, items: [])
        #expect(finder.load(in: CGRect(x: 80, y: 180, width: 400, height: 80)).ink == words.hello.union(words.team))
        #expect(finder.load(in: CGRect(x: 80, y: 180, width: 600, height: 600)).ink.count == rects.count)
        #expect(finder.load(in: CGRect(x: 600, y: 900, width: 50, height: 50)).isEmpty)
        let crossing = stroke([CGPoint(x: 100, y: 475), CGPoint(x: 380, y: 475)], number: 507)
        let partial = AreaFinder(strokes: [crossing], items: [])
        #expect(partial.load(in: CGRect(x: 355, y: 460, width: 60, height: 30)).isEmpty)
    }

    @Test func aLoopTakesOnlyWhatIsInIt() throws {
        let words = write(), finder = AreaFinder(strokes: model.drawing(for: key).strokes, items: [])
        let loop = try #require(LassoRecognizer.area(of: [
            CGPoint(x: 80, y: 180), CGPoint(x: 220, y: 180), CGPoint(x: 220, y: 250), CGPoint(x: 80, y: 250), CGPoint(x: 82, y: 184),
        ]))
        #expect(finder.load(in: loop).ink == words.hello)
        // A straight line across it is a box.
        let line = try #require(LassoRecognizer.area(of: [CGPoint(x: 80, y: 180), CGPoint(x: 260, y: 400), CGPoint(x: 450, y: 660)]))
        #expect(finder.load(in: line).ink == words.hello.union(words.team).union(words.name))
        #expect(LassoRecognizer.area(of: [CGPoint(x: 80, y: 180)]) == nil)
    }

    // MARK: In the frame

    @Test func aTapBringsMoreAndTakesOut() throws {
        let words = write()
        model.pick(load(words.hello), on: 0)
        #expect(model.picked?.ink.count == words.hello.count)
        #expect(model.isAllPicked(load(words.hello)))
        model.pickAlso(load(words.team), on: 0)
        #expect(model.picked?.ink.count == words.hello.count + words.team.count)
        let wide = try #require(model.picked?.rect)
        model.pickAlso(load(words.hello), on: 0)
        #expect(model.picked?.ink.count == words.team.count)
        #expect(try #require(model.picked?.rect).width < wide.width)
        model.pickAlso(load(words.team), on: 0)
        #expect(model.picked == nil)
    }

    @Test func oneThingAloneKeepsItsOwnFrame() throws {
        let words = write()
        inOneStep {
            model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 700, y: 900)))
            model.endTyping()
        }
        let note = try #require(model.items(on: 0).first)
        model.pick(load([], [note.id]), on: 0)
        #expect(model.chosenItem == note.id && model.picked == nil && model.addsMore)
        model.pickAlso(load(words.name), on: 0)
        #expect(model.chosenItem == nil)
        #expect(model.picked?.items == [note.id])
        #expect(model.picked?.ink.count == words.name.count)
        // Someone taps another thing, and the group is over.
        model.chosenItem = note.id
        #expect(model.picked == nil && !model.addsMore)
    }

    @Test func everythingOnAPage() throws {
        let words = write()
        #expect(model.hasSomething(on: 0))
        model.pickEverything(on: 0)
        #expect(model.picked?.ink.count == words.hello.count + words.team.count + words.name.count)
    }

    // MARK: What happens to it

    @Test func movingIsOneStepBack() throws {
        let words = write(), before = rects
        model.pick(load(words.hello), on: 0)
        let old = try #require(model.picked), way = CGAffineTransform(translationX: 200, y: 300)
        inOneStep { model.move(old, by: way) }
        for number in rects.indices {
            let move: CGFloat = words.hello.contains(number) ? 200 : 0
            #expect((rects[number].minX - before[number].minX - move).magnitude < 0.5)
        }
        #expect((try #require(model.picked).rect.minX - old.rect.minX - 200).magnitude < 0.5, "the frame goes along")
        #expect(model.picked?.ink.count == words.hello.count)
        undo.undo()
        #expect(zip(rects, before).allSatisfy { ($0.minX - $1.minX).magnitude < 0.5 && ($0.minY - $1.minY).magnitude < 0.5 })
        #expect(!undo.canUndo)
        #expect(model.picked == nil, "what was in the frame is somewhere else now")
    }

    @Test func largerInkAndLettersGoTogether() throws {
        let words = write()
        inOneStep {
            model.addText(at: PageSpot(page: 0, point: CGPoint(x: 300, y: 420)))
            model.typed(TypedText(plain: "a policy"))
            model.endTyping()
        }
        let text = try #require(model.items(on: 0).first), size = try #require(text.text?.size)
        model.pick(load(words.hello, [text.id]), on: 0)
        let old = try #require(model.picked), first = rects[0]
        let way = CGAffineTransform(translationX: -old.rect.minX, y: -old.rect.minY).concatenating(CGAffineTransform(scaleX: 1.5, y: 1.5))
            .concatenating(CGAffineTransform(translationX: old.rect.minX, y: old.rect.minY))
        inOneStep { model.move(old, by: way) }
        #expect((rects[0].height - first.height * 1.5).magnitude < 3)
        #expect(((model.item(text.id)?.text?.size ?? 0) - size * 1.5).magnitude < 0.01)
        undo.undo()
        #expect(model.item(text.id)?.text?.size == size)
    }

    @Test func colourCopyAndDelete() throws {
        let words = write(), count = rects.count
        model.pick(load(words.team), on: 0)
        inOneStep { model.colour(model.picked ?? Picked(page: 0, rect: .zero), .red, words: "red") }
        let colours = model.drawing(for: key).strokes.map(\.ink.color)
        #expect(colours.indices.filter { colours[$0] != colours[0] }.count == words.team.count)
        #expect(model.picked != nil, "someone may want to do more with it")
        inOneStep { model.duplicate(model.picked ?? Picked(page: 0, rect: .zero)) }
        #expect(rects.count == count + words.team.count)
        #expect(model.picked?.ink.count == words.team.count, "the copy is in the hand")
        inOneStep { model.delete(model.picked ?? Picked(page: 0, rect: .zero)) }
        #expect(rects.count == count)
        #expect(model.picked == nil)
        for _ in 0..<3 { undo.undo() }
        #expect(rects.count == count && !undo.canUndo)
    }

    @Test func whatWasCopiedComesBackOnAnotherPage() throws {
        let words = write(), count = rects.count
        model.pick(load(words.hello), on: 0)
        model.copy(try #require(model.picked))
        let found = try #require(ItemClipboard.read())
        guard case .group(let group) = found else { return #expect(Bool(false), "it is a group") }
        #expect(try PKDrawing(data: group.ink).strokes.count == words.hello.count)
        undo.beginUndoGrouping()
        #expect(try model.paste(at: PageSpot(page: 0, point: CGPoint(x: 600, y: 900))))
        undo.endUndoGrouping()
        #expect(rects.count == count + words.hello.count)
        #expect((try #require(model.picked).rect.midX - 600).magnitude < 12)
    }

    @Test func nothingWaitsForAFrameThatIsGone() {
        let tools = WritingTools()
        var one: DocumentModel? = DocumentModel(file: model.file, folder: model.folder, tools: tools)
        one?.record(PKDrawing(strokes: [stroke([CGPoint(x: 100, y: 100), CGPoint(x: 130, y: 130)], number: 0)]), for: key)
        one?.pick(load([0]), on: 0)
        #expect(tools.isHeld)
        one?.stopChoosing()
        #expect(!tools.isHeld)
        one?.pick(load([0]), on: 0)
        #expect(tools.isHeld)
        one = nil
        #expect(!tools.isHeld)
    }

    // MARK: To another page

    /// As on the screen, where every page has its own steps.
    private func secondPage() -> (steps: [InkKey: UndoManager], next: InkKey) {
        model.addPage(after: 0)
        let next = model.key(of: 1), steps = [key: UndoManager(), next: UndoManager()]
        for one in steps.values { one.groupsByEvent = false }
        model.history = { steps[$0] }
        model.steps = { steps[$0] }
        return (steps, next)
    }

    private func inOneStep(_ steps: [InkKey: UndoManager], _ change: () -> Void) {
        for one in steps.values { one.beginUndoGrouping() }
        change()
        for one in steps.values { one.endUndoGrouping() }
    }

    @Test func whatGoesToTheNextPageComesBackInOneStep() throws {
        let words = write(), count = rects.count, (steps, next) = secondPage()
        #expect(model.pageCount == 2 && next != key)
        let note = PageItem(page: 0, rect: CGRect(x: 90, y: 190, width: 500, height: 60), content: .note(TypedText(plain: "here")))
        model.set(model.drawing(for: key), items: [note], on: key, isStep: false)
        let id = try #require(model.items(on: 0).first?.id), place = rects[0]
        model.pick(load(words.hello, [id]), on: 0)
        let picked = try #require(model.picked)
        inOneStep(steps) { model.hand(picked, to: 1, by: CGAffineTransform(translationX: 30, y: 400)) }
        // The words on the note come along, and have no frame of their own.
        #expect(model.drawing(for: next).strokes.count == words.hello.count + words.team.count)
        #expect(model.drawing(for: key).strokes.count == count - words.hello.count - words.team.count)
        #expect(model.items(on: 0).isEmpty && model.items(on: 1).map(\.id) == [id])
        #expect(model.items(on: 1).first.map { abs($0.rect.minX - 120) < 1 && abs($0.rect.minY - 590) < 1 } == true)
        let there = try #require(model.drawing(for: next).strokes.first?.renderBounds)
        #expect(abs(there.minX - place.minX - 30) < 1.5 && abs(there.minY - place.minY - 400) < 1.5)
        #expect(model.picked?.page == 1 && model.picked?.ink.count == words.hello.count && model.picked?.items == [id])
        // Something new on that page stays there.
        model.record(PKDrawing(strokes: model.drawing(for: next).strokes + [stroke([CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 12)], number: 99)]), for: next)
        steps[next]?.undo()
        #expect(model.drawing(for: next).strokes.count == 1)
        #expect(rects.count == count && model.items(on: 0).map(\.id) == [id] && model.items(on: 1).isEmpty)
        #expect(rects.contains { abs($0.minX - place.minX) < 1.5 && abs($0.minY - place.minY) < 1.5 })
        // It is gone from the other page's steps too, or it would go twice.
        #expect(steps[key]?.canUndo == false)
        steps[next]?.redo()
        #expect(model.drawing(for: next).strokes.count == 1 + words.hello.count + words.team.count)
        #expect(model.items(on: 1).map(\.id) == [id] && rects.count == words.name.count)
    }

    @Test func thePageItCameFromBringsItBackToo() throws {
        let words = write(), count = rects.count, (steps, next) = secondPage()
        model.pick(load(words.name), on: 0)
        let picked = try #require(model.picked)
        inOneStep(steps) { model.hand(picked, to: 1, by: .identity) }
        #expect(model.drawing(for: next).strokes.count == words.name.count)
        steps[key]?.undo()
        #expect(model.drawing(for: next).strokes.isEmpty && rects.count == count)
        #expect(steps[next]?.canUndo == false)
    }

    /// The same with a button instead of a finger.
    @Test func aButtonTakesItToTheNextPage() throws {
        let words = write(), count = rects.count, place = rects[0], (steps, next) = secondPage()
        #expect(model.page(beside: 0, by: 1) == 1 && model.page(beside: 0, by: -1) == nil && model.page(beside: 1, by: 1) == nil)
        model.pick(load(words.hello), on: 0)
        let picked = try #require(model.picked)
        inOneStep(steps) { model.hand(picked, to: 1) }
        #expect(model.drawing(for: next).strokes.count == words.hello.count && rects.count == count - words.hello.count)
        // As high as it was, and the page comes into sight.
        let there = try #require(model.drawing(for: next).strokes.first?.renderBounds)
        #expect(abs(there.minX - place.minX) < 1.5 && abs(there.minY - place.minY) < 1.5)
        #expect(model.picked?.page == 1 && model.target?.page == 1)
        steps[next]?.undo()
        #expect(model.drawing(for: next).strokes.isEmpty && rects.count == count)
    }

    // MARK: Clean shapes

    @Test func writingGuideAlignsNearbyStrokesTogether() throws {
        let first = stroke([CGPoint(x: 100, y: 180), CGPoint(x: 120, y: 201)], number: 301)
        let second = stroke([CGPoint(x: 126, y: 181), CGPoint(x: 145, y: 202)], number: 302)
        let low = stroke([CGPoint(x: 150, y: 190), CGPoint(x: 160, y: 210)], number: 303)
        let otherLine = stroke([CGPoint(x: 100, y: 230), CGPoint(x: 120, y: 251)], number: 304)
        let far = stroke([CGPoint(x: 600, y: 180), CGPoint(x: 620, y: 201)], number: 305)
        let ink = [first, second, low, otherLine, far]

        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        #expect(alignment.indices == [0, 1, 2])
        let moved = WritingGuide.applying(alignment, to: ink).map(\.renderBounds)
        #expect(abs(moved[0].maxY - moved[1].maxY) < 0.01)
        #expect(abs(moved[1].maxY - moved[2].maxY) < 0.01)
        #expect(moved[3] == otherLine.renderBounds && moved[4] == far.renderBounds)
    }

    @Test func writingGuideStraightensAWholeLine() throws {
        let ink = [
            stroke([CGPoint(x: 100, y: 180), CGPoint(x: 120, y: 201)], number: 311),
            stroke([CGPoint(x: 150, y: 184), CGPoint(x: 170, y: 205)], number: 312),
            stroke([CGPoint(x: 200, y: 188), CGPoint(x: 220, y: 209)], number: 313),
        ]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 2))
        let moved = WritingGuide.applying(alignment, to: ink)
        let firstBaseline = moved[0].renderBounds.maxY
        let lastBaseline = moved[2].renderBounds.maxY

        #expect(abs(alignment.tilt) > 0.05)
        #expect(abs(firstBaseline - lastBaseline) < 0.01)
        #expect(abs(lastBaseline - ink[1].renderBounds.maxY) < 0.01)
        // Every letter moves straight up or down; none of them turns.
        for (before, after) in zip(ink, moved) {
            #expect(abs(after.transform.b) < 0.0001 && abs(after.transform.c) < 0.0001)
            #expect(abs(after.renderBounds.width - before.renderBounds.width) < 0.01)
            #expect(abs(after.renderBounds.height - before.renderBounds.height) < 0.01)
        }
        #expect(moved[0].renderBounds.minY > ink[0].renderBounds.minY)
        #expect(moved[2].renderBounds.minY < ink[2].renderBounds.minY)
    }

    @Test func newHandwritingHelpSettingsRemainBackwardCompatible() throws {
        let older = try JSONDecoder().decode(WritingIndex.self, from: Data("{}".utf8))
        #expect(older.alignsLetters == nil && older.fixesLetterShapes == nil)
        var current = older
        current.alignsLetters = true
        current.fixesLetterShapes = true
        let saved = try JSONEncoder().encode(current)
        #expect(try JSONDecoder().decode(WritingIndex.self, from: saved) == current)
    }

    @Test func smoothingPreservesEndpointsAndReducesJitter() {
        let rough = (0...20).map { CGPoint(x: CGFloat($0) * 5, y: $0.isMultiple(of: 2) ? 1 : -1) }
        let original = stroke(rough, number: 306)
        let smoothed = WritingSmoother.corrected(original)
        let points = smoothed.path.map(\.location)
        let inner = points.dropFirst().dropLast().map(\.y)

        #expect(points.first == rough.first)
        #expect(points.last == rough.last)
        #expect((inner.max() ?? 0) - (inner.min() ?? 0) < 2)
        #expect(original.path.map(\.location) == rough)
    }

    @Test func shapeHelpKeepsCornersAndRoundCurves() {
        var cornered = (0...12).map { CGPoint(x: 100 + CGFloat($0) * 4, y: 200) }
        cornered += (1...12).map { CGPoint(x: 148, y: 200 + CGFloat($0) * 4) }
        let corner = cornered[12]
        let fixedCorner = WritingSmoother.corrected(stroke(cornered, number: 307)).path.map(\.location)
        #expect(hypot(fixedCorner[12].x - corner.x, fixedCorner[12].y - corner.y) < 0.01)

        let circle = (0...60).map { index -> CGPoint in
            let angle = CGFloat(index) / 60 * 2 * CGFloat.pi
            return CGPoint(x: 300 + 20 * cos(angle), y: 300 + 20 * sin(angle))
        }
        let fixedCircle = WritingSmoother.corrected(stroke(circle, number: 308)).path.map(\.location)
        let farthest = zip(circle, fixedCircle).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
        #expect(farthest < 0.2)
    }

    @Test func shapeHelpCalmsCurvesWithoutShrinkingThemAndStaysStable() {
        let circle = (0...60).map { index -> CGPoint in
            let angle = CGFloat(index) / 60 * 2 * CGFloat.pi
            let radius: CGFloat = 20 + (index.isMultiple(of: 2) ? 1 : -1)
            return CGPoint(x: 300 + radius * cos(angle), y: 300 + radius * sin(angle))
        }
        let first = WritingSmoother.corrected(stroke(circle, number: 320))
        let second = WritingSmoother.corrected(first)
        let once = first.path.map(\.location)
        #expect(once == second.path.map(\.location))
        let inner = once.dropFirst().dropLast()
        let rough = circle.dropFirst().dropLast().map { abs(hypot($0.x - 300, $0.y - 300) - 20) }.max() ?? 0
        let furthest = inner.map { abs(hypot($0.x - 300, $0.y - 300) - 20) }.max() ?? 0
        let average = inner.map { hypot($0.x - 300, $0.y - 300) }.reduce(0, +) / CGFloat(inner.count)
        #expect(rough > 0.8)
        #expect(furthest < 0.3)
        #expect(abs(average - 20) < 0.15)
    }

    @Test func shapeHelpKeepsStrokeDetailsAndWorksInPageCoordinates() {
        let rough = (0...20).map { CGPoint(x: 100 + CGFloat($0) * 5, y: 200 + ($0.isMultiple(of: 2) ? 1.5 : -1.5)) }
        let plain = stroke(rough, number: 309)
        let fixed = WritingSmoother.corrected(plain)
        let old = plain.path.map { $0 }, new = fixed.path.map { $0 }
        #expect(old.count == new.count)
        #expect(new.first?.location == old.first?.location && new.last?.location == old.last?.location)
        for (before, after) in zip(old, new) {
            #expect(after.timeOffset == before.timeOffset && after.size == before.size)
            #expect(after.opacity == before.opacity && after.force == before.force)
            #expect(after.azimuth == before.azimuth && after.altitude == before.altitude)
        }

        let way = CGAffineTransform(rotationAngle: 0.35).concatenating(CGAffineTransform(translationX: 40, y: 60))
        var turned = plain
        turned.transform = way
        let smoothTurned = WritingSmoother.corrected(turned)
        #expect(smoothTurned.transform == way)
        let before = plain.path.map { $0.location.applying(way) }
        let after = smoothTurned.path.map { $0.location.applying(smoothTurned.transform) }
        #expect(hypot(before[0].x - after[0].x, before[0].y - after[0].y) < 0.01)
        #expect(hypot(before[20].x - after[20].x, before[20].y - after[20].y) < 0.01)
        #expect(spread(before) > 2.5 && spread(after) < 0.5)
    }

    @Test func shapeHelpLeavesHighlightersAndErasedLinesAlone() {
        let rough = (0...20).map { CGPoint(x: 100 + CGFloat($0) * 5, y: 200 + ($0.isMultiple(of: 2) ? 1.5 : -1.5)) }
        let marker = stroke(rough, number: 310, ink: .marker)
        #expect(WritingSmoother.corrected(marker).path.map(\.location) == rough)
        let pen = stroke(rough, number: 311)
        let erased = PKStroke(
            ink: pen.ink, path: pen.path, transform: pen.transform,
            mask: UIBezierPath(rect: CGRect(x: 100, y: 190, width: 150, height: 40))
        )
        #expect(WritingSmoother.corrected(erased).path.map(\.location) == rough)
    }

    @Test func shapeHelpCanBeAppliedToAChosenSelectionAndUndone() throws {
        let rough = (0...20).map { CGPoint(x: 100 + CGFloat($0) * 5, y: 200 + ($0.isMultiple(of: 2) ? 1.5 : -1.5)) }
        model.record(PKDrawing(strokes: [stroke(rough, number: 312)]), for: key)
        let before = model.drawing(for: key)
        model.pick(load([0]), on: 0)
        let picked = try #require(model.picked)
        #expect(model.canFixLetterShapes(picked))
        inOneStep { model.fixLetterShapes(picked) }
        let fixed = try #require(model.drawing(for: key).strokes.first)
        let inner = fixed.path.map(\.location).dropFirst().dropLast().map(\.y)
        #expect((inner.max() ?? 0) - (inner.min() ?? 0) < 0.5)
        let now = try #require(model.picked)
        #expect(now.ink.count == picked.ink.count && !model.canFixLetterShapes(now))
        undo.undo()
        #expect(model.drawing(for: key) == before)
    }

    @Test func alignLettersLiftsLettersButNotDescenders() throws {
        let normal = (0..<4).map { index in
            let x = 100 + CGFloat(index) * 30
            let end: [CGFloat] = [208, 210.5, 209, 211]
            return stroke([CGPoint(x: x, y: end[index] - 20), CGPoint(x: x + 12, y: end[index])], number: 400 + index)
        }
        let descender = stroke([CGPoint(x: 220, y: 200), CGPoint(x: 232, y: 228)], number: 410)
        let ink = normal + [descender]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 4))
        #expect(alignment.indices == [0, 1, 2, 3, 4])
        let moved = WritingGuide.applying(alignment, to: ink)
        let guide = moved.dropLast().map(\.renderBounds.maxY).max() ?? 0
        for stroke in moved.dropLast() {
            #expect(abs(stroke.renderBounds.maxY - guide) < 0.01)
        }
        #expect(moved[4].renderBounds.maxY - guide > 6)
    }

    @Test func alignLettersLeavesHighlightersWhereTheyAre() throws {
        let marker = stroke([CGPoint(x: 100, y: 190), CGPoint(x: 190, y: 190)], number: 770, ink: .marker)
        let letters = (0..<3).map { index in
            stroke([CGPoint(x: 110 + CGFloat(index) * 30, y: 180), CGPoint(x: 122 + CGFloat(index) * 30, y: 201)], number: 771 + index)
        }
        let ink = [marker] + letters
        #expect(WritingGuide.alignment(in: ink, around: 0) == nil)
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 3))
        #expect(alignment.indices == [1, 2, 3])
        #expect(WritingGuide.applying(alignment, to: ink)[0].renderBounds == marker.renderBounds)
    }

    @Test func alignLettersCanBeAppliedToAChosenSelectionAndUndone() throws {
        let helloPoints = blockLetters("HELL", at: CGPoint(x: 100, y: 200), height: 30)
        let teamPoints = blockLetters("TEAM", at: CGPoint(x: 260, y: 200), height: 30)
        let namePoints = blockLetters("NAME", at: CGPoint(x: 100, y: 600), height: 30)
        let all = helloPoints + teamPoints + namePoints
        var strokes = all.enumerated().map { stroke($1, number: $0) }
        // Letters written unevenly. H's three strokes move as one letter.
        let uneven: [(ClosedRange<Int>, CGFloat)] = [
            (0...2, -3), (3...6, 1), (7...7, 4), (8...8, -2),
            (18...18, -2), (19...20, 3), (21...21, -1), (22...25, 2),
        ]
        for (range, dy) in uneven {
            for index in range where strokes.indices.contains(index) {
                strokes[index] = strokes[index].moved(by: CGAffineTransform(translationX: 0, y: dy))
            }
        }
        model.record(PKDrawing(strokes: strokes), for: key)
        let words = (
            hello: Set(0..<helloPoints.count),
            team: Set(helloPoints.count..<(helloPoints.count + teamPoints.count)),
            name: Set((helloPoints.count + teamPoints.count)..<all.count)
        )
        #expect(model.index.showsWritingGuides != true)
        let before = model.drawing(for: key), beforeBounds = rects
        let chosen = words.hello.union(words.name)
        model.pick(load(chosen), on: 0)
        let picked = try #require(model.picked)
        #expect(model.canAlignLetters(picked))
        inOneStep { model.alignLetters(picked) }
        let after = model.drawing(for: key).strokes, afterBounds = after.map(\.renderBounds)
        let hello = try #require(words.hello.min()), name = try #require(words.name.min())
        // Each line stays at its own middle height and all its letters meet there.
        let helloGuide = afterBounds[hello].maxY
        let nameGuide = afterBounds[name].maxY
        #expect(abs(helloGuide - 229.5) < 0.6)
        #expect(abs(nameGuide - 632) < 0.6)
        for index in words.hello where beforeBounds[index].height > 5 {
            #expect(abs(afterBounds[index].maxY - helloGuide) < 0.6)
        }
        for index in words.name where beforeBounds[index].height > 5 {
            #expect(abs(afterBounds[index].maxY - nameGuide) < 0.6)
        }
        for index in words.team { #expect(afterBounds[index] == beforeBounds[index]) }
        #expect(afterBounds[hello] != beforeBounds[hello])
        let now = try #require(model.picked)
        #expect(now.ink.count == picked.ink.count && !model.canAlignLetters(now))
        undo.undo()
        #expect(model.drawing(for: key) == before)
    }

    @Test func anAlignmentThatLeavesThePaperIsNotUsable() throws {
        let ink = (0..<3).map { index in
            let x = 100 + CGFloat(index) * 30
            return stroke([CGPoint(x: x, y: 11), CGPoint(x: x + 12, y: 22)], number: 760 + index)
        }
        let paper = CGRect(x: 0, y: 0, width: 400, height: 400)
        let safe = try #require(WritingGuide.alignment(in: ink, around: 2))
        #expect(safe.largestShift < 0.01)
        #expect(WritingGuide.fits(safe, in: ink, paper: paper))
        let outside = WritingGuide.Alignment(indices: [0], offset: -12, tilt: 0, shifts: [0: -12])
        #expect(!WritingGuide.fits(outside, in: ink, paper: paper))
        #expect(WritingGuide.fits(outside, in: ink, paper: paper.offsetBy(dx: 0, dy: -5)))
    }

    @Test func alignLettersKeepsMultiStrokeLettersWhole() throws {
        let hPoints = blockLetters("H", at: CGPoint(x: 100, y: 200), height: 30)
        var ink = hPoints.enumerated().map { stroke($1, number: 420 + $0) }
        // One side of the H sits four points low. Its bar and other side
        // belong to the same letter, so all three move together.
        ink[1] = ink[1].moved(by: CGAffineTransform(translationX: 0, y: 4))
        let iPoints = blockLetters("I", at: CGPoint(x: 180, y: 200), height: 30)
        ink += iPoints.enumerated().map { stroke($1, number: 430 + $0) }
        let before = ink.map(\.renderBounds)
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        #expect(alignment.indices == [0, 1, 2, 3])
        let after = WritingGuide.applying(alignment, to: ink).map(\.renderBounds)
        // The low side of the H moves up to the line. The bar stays with the
        // side it sits on, and the letter keeps its shape.
        let guide = after[3].maxY
        #expect(abs(after[0].maxY - guide) < 0.01)
        #expect(abs(after[1].maxY - guide) < 0.01)
        #expect(abs(after[2].maxY - before[2].maxY) < 0.01)
        #expect(abs((after[2].minY + after[2].maxY) / 2 - (after[0].minY + after[0].maxY) / 2) < 0.01)
        for index in 0..<4 {
            #expect(abs(after[index].width - before[index].width) < 0.05)
            #expect(abs(after[index].height - before[index].height) < 0.05)
        }
        #expect(abs((alignment.shifts[1] ?? 0) + 4) < 0.01)
    }

    @Test func alignLettersKeepsRowsAtTheirOwnBaselines() throws {
        func row(_ bottoms: [CGFloat], number: Int) -> [PKStroke] {
            bottoms.enumerated().map { index, bottom in
                let x = 100 + CGFloat(index) * 30
                let end = bottom - 1.5
                return stroke([CGPoint(x: x, y: end - 21), CGPoint(x: x + 12, y: end)], number: number + index)
            }
        }
        // Both rows are nearest the same 28 point guide. Each keeps its own
        // height and its spacing from the other instead of jumping to the grid.
        let ink = row([183, 185, 182], number: 440) + row([208, 206, 209], number: 443)
        let plans = WritingGuide.alignments(in: ink, indices: Array(ink.indices))
        #expect(plans.count == 2)
        let moved = plans.reduce(ink) { WritingGuide.applying($1, to: $0) }
        for index in 0..<3 { #expect(abs(moved[index].renderBounds.maxY - 183) < 0.01) }
        for index in 3..<6 { #expect(abs(moved[index].renderBounds.maxY - 208) < 0.01) }
    }

    @Test func alignLettersAlignsWordsAcrossAWideGapTogether() throws {
        func row(from x: CGFloat, bottoms: [CGFloat], number: Int) -> [PKStroke] {
            bottoms.enumerated().map { index, bottom in
                let place = x + CGFloat(index) * 30
                let end = bottom - 1.5
                return stroke([CGPoint(x: place, y: end - 21), CGPoint(x: place + 12, y: end)], number: number + index)
            }
        }
        // Two parts of one row apart by a wide word space share one baseline.
        let ink = row(from: 100, bottoms: [183, 185, 182], number: 450)
            + row(from: 260, bottoms: [186, 184, 187], number: 453)
        let plans = WritingGuide.alignments(in: ink, indices: Array(ink.indices))
        #expect(plans.count == 1)
        let moved = plans.reduce(ink) { WritingGuide.applying($1, to: $0) }
        for stroke in moved {
            #expect(abs(stroke.renderBounds.maxY - 184.5) < 0.01)
        }
    }

    @Test func alignLettersPullsDownAFloatingLetterButNotADescender() throws {
        let bottoms: [CGFloat] = [200, 200, 193, 200]
        var ink = bottoms.enumerated().map { index, bottom in
            let x = 100 + CGFloat(index) * 30
            return stroke([CGPoint(x: x, y: bottom - 22), CGPoint(x: x + 12, y: bottom - 1.5)], number: 460 + index)
        }
        // A descender starts near the short letters and reaches below the line.
        ink.append(stroke([CGPoint(x: 220, y: 187), CGPoint(x: 226, y: 205), CGPoint(x: 232, y: 210.5)], number: 464))
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        #expect(abs((alignment.shifts[2] ?? 0) - 7) < 0.1)
        let moved = WritingGuide.applying(alignment, to: ink).map(\.renderBounds)
        #expect(abs(moved[0].maxY - 200) < 0.1)
        #expect(abs(moved[2].maxY - moved[0].maxY) < 0.1)
        #expect(moved[4].maxY - moved[0].maxY > 6)
    }

    @Test func alignLettersWorksOnInkMovedWithATransform() throws {
        let way = CGAffineTransform(rotationAngle: 0.2).concatenating(CGAffineTransform(translationX: 120, y: 40))
        let ink = (0..<3).map { index -> PKStroke in
            var one = stroke(
                [CGPoint(x: 100 + CGFloat(index) * 30, y: 180), CGPoint(x: 112 + CGFloat(index) * 30, y: 201)],
                number: 470 + index
            )
            one.transform = way
            return one
        }
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        let moved = WritingGuide.applying(alignment, to: ink)
        let guide = moved.map(\.renderBounds.maxY).sorted()[1]
        for one in moved {
            #expect(abs(one.renderBounds.maxY - guide) < 0.01)
        }
        for (before, after) in zip(ink, moved) {
            #expect(abs(after.transform.b - before.transform.b) < 0.0001)
            #expect(abs(after.transform.c - before.transform.c) < 0.0001)
        }
        #expect(moved[0].transform != ink[0].transform)
        #expect(moved[2].transform != ink[2].transform)
    }

    @Test func alignLettersFindsTheBaselineUnderDescenders() throws {
        let normal = stroke([CGPoint(x: 100, y: 176), CGPoint(x: 100, y: 200)], number: 480)
        let first = letter("g", x: 130, baseline: 203, number: 481)
        let second = letter("g", x: 160, baseline: 203, number: 482)
        let ink = [normal, first, second]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        let moved = WritingGuide.applying(alignment, to: ink)
        let guide = moved[0].renderBounds.maxY
        #expect(abs(guide - normal.renderBounds.maxY) < 0.01)
        #expect(moved[1].renderBounds.maxY - guide > 6)
        #expect(moved[2].renderBounds.maxY - guide > 6)
    }

    @Test func alignLettersLevelsShortLettersWrittenLowTogether() throws {
        // All letters have the same short height, and two sit five points low.
        // They are letters, not descenders, so all four meet one line.
        let ink = [
            letter("o", x: 100, baseline: 200, number: 540),
            letter("o", x: 125, baseline: 205, number: 541),
            letter("o", x: 150, baseline: 205, number: 542),
            letter("o", x: 175, baseline: 200, number: 543),
        ]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        let moved = WritingGuide.applying(alignment, to: ink).map(\.renderBounds)
        let guide = moved[0].maxY
        #expect(abs(guide - 204) < 0.6)
        for bound in moved { #expect(abs(bound.maxY - guide) < 0.01) }
    }

    @Test func alignLettersLevelsEveryLetterWithoutTurningIt() throws {
        // A slanted line "h o g g g". The tall and short letters meet one level
        // line; the tails stay below it, following the slant of the line.
        let ink = [
            letter("h", x: 100, baseline: 200, number: 500),
            letter("o", x: 125, baseline: 202, number: 501),
            letter("g", x: 150, baseline: 204, number: 502),
            letter("g", x: 175, baseline: 206, number: 503),
            letter("g", x: 200, baseline: 208, number: 504, width: 12),
        ]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 0))
        #expect(alignment.indices == [0, 1, 2, 3, 4])
        let moved = WritingGuide.applying(alignment, to: ink)
        let bounds = moved.map(\.renderBounds)
        let guide = bounds[0].maxY
        #expect(abs(guide - 202.5) < 0.6)
        #expect(abs(bounds[1].maxY - guide) < 0.01)
        for index in [2, 3, 4] { #expect(bounds[index].maxY - guide > 8) }
        #expect(bounds[2].maxY < bounds[4].maxY)
        for (before, after) in zip(ink, moved) {
            #expect(abs(after.transform.b) < 0.0001 && abs(after.transform.c) < 0.0001)
            #expect(abs(after.renderBounds.width - before.renderBounds.width) < 0.01)
            #expect(abs(after.renderBounds.height - before.renderBounds.height) < 0.01)
        }
        // The two letters on the line moved by different amounts to meet.
        #expect((alignment.shifts[0] ?? 0) > 0.5 && (alignment.shifts[1] ?? 0) < -0.5)
    }

    @Test func autoAlignmentJoinsAngledLettersWhileKeepingTheOtherRow() throws {
        func one(_ x: CGFloat, _ bottom: CGFloat, _ number: Int) -> PKStroke {
            stroke([CGPoint(x: x, y: bottom - 30), CGPoint(x: x + 12, y: bottom)], number: number)
        }
        let ink = [one(100, 200, 540), one(125, 239, 541), one(125, 219, 542)]
        let plan = try #require(WritingGuide.alignment(in: ink, around: 2, adjusting: [2]))
        let moved = WritingGuide.applying(plan, to: ink)
        #expect(moved[2].renderBounds.maxY == ink[0].renderBounds.maxY)
        #expect(moved[1].renderBounds == ink[1].renderBounds)
        #expect(moved[0].renderBounds == ink[0].renderBounds)
    }

    @Test func alignLettersKeepsABarFromJoiningTheNextLetter() throws {
        // A bar over two close stems belongs to one letter. The low stem
        // beside it is still its own letter and moves to the line alone.
        let ink = [
            stroke([CGPoint(x: 100, y: 170), CGPoint(x: 100, y: 200)], number: 570),
            stroke([CGPoint(x: 98, y: 170), CGPoint(x: 112, y: 170)], number: 571),
            stroke([CGPoint(x: 111, y: 173), CGPoint(x: 111, y: 203)], number: 572),
            stroke([CGPoint(x: 160, y: 170), CGPoint(x: 160, y: 200)], number: 573),
        ]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 1))
        #expect(alignment.indices == [0, 1, 2, 3])
        let moved = WritingGuide.applying(alignment, to: ink).map(\.renderBounds)
        let guide = moved[0].maxY
        #expect(abs(alignment.shifts[0] ?? 0) < 0.01)
        #expect(abs(alignment.shifts[1] ?? 0) < 0.01)
        #expect(abs((alignment.shifts[2] ?? 0) + 3) < 0.01)
        #expect(abs(moved[2].maxY - guide) < 0.01)
        #expect(abs(moved[3].maxY - guide) < 0.01)
    }

    @Test func alignLettersFollowsAnUphillLineWithATail() throws {
        // Four letters written uphill. The tall letters on the left sit
        // lower than the short letter, and the tail hangs below the line.
        let line: (CGFloat) -> CGFloat = { x in 201.5 - 0.08 * (x - 100) }
        let ink = [
            letter("h", x: 100, baseline: line(100) - 1.5, number: 560),
            letter("o", x: 130, baseline: line(130) - 1.5, number: 561),
            letter("h", x: 160, baseline: line(160) - 1.5, number: 562),
            letter("g", x: 200, baseline: line(200) - 1.5, number: 563),
        ]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 0))
        #expect(alignment.indices == [0, 1, 2, 3])
        let moved = WritingGuide.applying(alignment, to: ink).map(\.renderBounds)
        let guide = moved[0].maxY
        #expect(abs(guide - 199.1) < 0.6)
        for index in 0..<3 { #expect(abs(moved[index].maxY - guide) < 0.01) }
        #expect(moved[3].maxY - guide > 6)
    }

    @Test func autoAlignmentJoinsTheLineThatIsAlreadyThere() throws {
        let existing = [
            letter("h", x: 100, baseline: 200, number: 520),
            letter("o", x: 125, baseline: 200, number: 521),
        ]
        let next = [
            letter("h", x: 160, baseline: 207, number: 522),
            letter("o", x: 185, baseline: 207, number: 523),
        ]
        let ink = existing + next
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 2, adjusting: [2, 3]))
        #expect(alignment.indices == [2, 3])
        let moved = WritingGuide.applying(alignment, to: ink)
        let guide = existing[0].renderBounds.maxY
        for index in 0..<2 { #expect(moved[index].renderBounds == existing[index].renderBounds) }
        for index in 2..<4 { #expect(abs(moved[index].renderBounds.maxY - guide) < 0.01) }

        // A letter floating above the line comes down to it.
        let floating = existing + [letter("o", x: 160, baseline: 194, number: 524)]
        let above = try #require(WritingGuide.alignment(in: floating, around: 2, adjusting: [2]))
        let lowered = WritingGuide.applying(above, to: floating)
        #expect(abs(lowered[2].renderBounds.maxY - guide) < 0.01)

        // A tail written beside the line stays below it.
        let tailed = existing + [letter("g", x: 160, baseline: 200, number: 525)]
        let tail = try #require(WritingGuide.alignment(in: tailed, around: 2, adjusting: [2]))
        let kept = WritingGuide.applying(tail, to: tailed)
        #expect(kept[2].renderBounds.maxY - guide > 8)
    }

    @Test func alignLettersAlignsJoinedWordsWrittenInOneStroke() throws {
        func word(from x: CGFloat, top: CGFloat, bottom: CGFloat, number: Int) -> PKStroke {
            let points = (0...50).map { step -> CGPoint in
                let share = CGFloat(step) / 50
                return CGPoint(
                    x: x + share * 220,
                    y: top + (bottom - top) * share + (step.isMultiple(of: 2) ? 0 : 1)
                )
            }
            return stroke(points, number: number)
        }
        // Two long words, each written without lifting the pen.
        let ink = [word(from: 100, top: 180, bottom: 202, number: 530), word(from: 360, top: 188, bottom: 210, number: 531)]
        let alignment = try #require(WritingGuide.alignment(in: ink, around: 0))
        #expect(alignment.indices == [0, 1])
        let moved = WritingGuide.applying(alignment, to: ink)
        let guide = (ink[0].renderBounds.maxY + ink[1].renderBounds.maxY) / 2
        for (before, after) in zip(ink, moved) {
            #expect(abs(after.renderBounds.maxY - guide) < 0.01)
            #expect(abs(after.renderBounds.width - before.renderBounds.width) < 0.01)
        }
    }

    @Test(arguments: [false, true])
    func writingHelpTogglesActWhenThePenLifts(commitsAfterLift: Bool) throws {
        model.changeIndex { $0.alignsLetters = true; $0.fixesLetterShapes = true }
        let view = DocumentPagesView(model: model, content: DocumentPages.Content(
            layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: .write, liftedCovers: [], target: nil,
            allowsFinger: false, accent: .blue
        ))
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        let page = try #require(view.pages[0])
        let first = stroke([CGPoint(x: 100, y: 180), CGPoint(x: 112, y: 201)], number: 811)
        let second = stroke([CGPoint(x: 130, y: 180), CGPoint(x: 142, y: 201)], number: 812)
        page.canvas.load(PKDrawing(strokes: [first, second]))
        page.canvasViewDidBeginUsingTool(page.canvas)
        let rough = (0...20).map { index -> CGPoint in
            let progress = CGFloat(index) / 20
            let shake: CGFloat = index.isMultiple(of: 2) ? 1.5 : -1.5
            return CGPoint(x: 160 + 12 * progress, y: 181 + 21 * progress + shake)
        }
        if commitsAfterLift { page.canvasViewDidEndUsingTool(page.canvas) }
        page.canvas.ink = PKDrawing(strokes: page.canvas.ink.strokes + [stroke(rough, number: 813)])
        if commitsAfterLift {
            page.canvasViewDrawingDidChange(page.canvas)
        } else {
            page.canvasViewDidEndUsingTool(page.canvas)
        }

        let after = model.drawing(for: key).strokes
        #expect(after.count == 3)
        let guide = after[0].renderBounds.maxY
        #expect(abs(guide - 202.5) < 0.01)
        #expect(after.prefix(3).allSatisfy { abs($0.renderBounds.maxY - guide) < 0.75 })
        let shaped = after[2].path.map { $0.location.applying(after[2].transform) }
        #expect(spread(shaped) < 0.5)
    }

    /// A line that shakes a little, and letters beside it that stay letters.
    @Test func aLineThatIsThereAlreadyBecomesClean() throws {
        let words = write()
        let rough = (0...30).map { CGPoint(x: 100 + Double($0) * 10, y: 800 + ($0.isMultiple(of: 2) ? 2 : -2)) }
        model.record(PKDrawing(strokes: model.drawing(for: key).strokes + [stroke(rough, number: 200)]), for: key)
        let number = model.drawing(for: key).strokes.count - 1
        model.pick(load(words.name), on: 0)
        let letters = try #require(model.picked)
        #expect(!model.canClean(letters), "Letters are no shapes")
        model.pick(load(words.name.union([number])), on: 0)
        let picked = try #require(model.picked), before = rects
        #expect(model.canClean(picked))
        inOneStep { model.clean(picked) }
        let clean = try #require(model.drawing(for: key).strokes.last)
        #expect(clean.path.allSatisfy { abs($0.location.y - 802) < 0.5 } && clean.renderBounds.width > 280)
        #expect(rough.contains { abs($0.y - 802) > 3 })
        #expect(Array(rects.dropLast()) == Array(before.dropLast()))
        // It stays in the frame, and there is nothing left to clean.
        let now = try #require(model.picked)
        #expect(now.ink.count == picked.ink.count && !model.canClean(now))
        undo.undo()
        #expect(abs((rects.last?.height ?? 0) - (before.last?.height ?? 0)) < 0.5)
    }

    // MARK: On the screen

    @Test func aFingerFindsTheNextPage() throws {
        _ = secondPage()
        let view = DocumentPagesView(model: model, content: DocumentPages.Content(
            layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: .write, liftedCovers: [], target: nil,
            allowsFinger: false, accent: .blue
        ))
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        let page = try #require(view.pages[0]), next = try #require(view.pages[1])
        #expect(page.onOther?(CGPoint(x: 300, y: 300)) == nil)
        #expect(page.onOther?(CGPoint(x: 300, y: page.bounds.maxY + 200)) === next)
        #expect(next.onOther?(CGPoint(x: 300, y: -200)) === page)
        // Between two pages it still belongs to its own one.
        #expect(page.onOther?(CGPoint(x: 300, y: page.bounds.maxY + 1)) == nil)
        page.reaches(beyond: true)
        #expect(!page.clipsToBounds)
        page.putDown()
        #expect(page.clipsToBounds)
    }

    @Test func thePageShowsOneFrame() throws {
        let words = write()
        func content(hasLasso: Bool = false) -> DocumentPages.Content {
            DocumentPages.Content(
                layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: .write, liftedCovers: [],
                chosenItem: model.chosenItem, picked: model.picked, hasLasso: hasLasso, target: nil, allowsFinger: false, accent: .blue
            )
        }
        let view = DocumentPagesView(model: model, content: content())
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        let page = try #require(view.pages[0])
        func frames() -> [ItemFrameView] { page.subviews.compactMap { $0 as? ItemFrameView } }
        #expect(frames().isEmpty)
        model.pick(load(words.hello), on: 0)
        view.show(content())
        #expect(frames().count == 1)
        #expect(frames().first?.accessibilityIdentifier == "subjects.picked.frame")
        #expect(page.canvas.isUserInteractionEnabled)
        // With the lasso the pencil chooses, so the ink is out of its reach.
        view.show(content(hasLasso: true))
        #expect(page.hasLasso && !page.canvas.isUserInteractionEnabled)
        model.stopChoosing()
        view.show(content())
        #expect(frames().isEmpty)
        #expect(!page.hasLasso && page.canvas.isUserInteractionEnabled)
    }

    @Test func guidesLeaveThePrintedSlideClear() {
        let print = CGRect(x: 0, y: 0, width: 1000, height: 560)
        let paper = CGRect(x: -200, y: 0, width: 1350, height: 850)
        #expect(WritingGuide.areas(in: print, outside: print).isEmpty)
        #expect(WritingGuide.areas(in: paper, outside: print) == [
            CGRect(x: -200, y: 0, width: 200, height: 560),
            CGRect(x: 1000, y: 0, width: 150, height: 560),
            CGRect(x: -200, y: 560, width: 1350, height: 290),
        ])
    }

    @Test func inTheHandTheInkIsSafe() throws {
        let words = write(), count = rects.count
        model.pick(load(words.hello), on: 0)
        let view = DocumentPagesView(model: model, content: DocumentPages.Content(
            layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: .write, liftedCovers: [],
            picked: model.picked, target: nil, allowsFinger: false, accent: .blue
        ))
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        let page = try #require(view.pages[0]), picked = try #require(model.picked)
        page.pickUp(model.load(of: picked))
        #expect(page.canvas.drawing.strokes.count == count - words.hello.count)
        #expect(model.drawing(for: key).strokes.count == count)
        page.carry(CGAffineTransform(translationX: 50, y: 20))
        model.move(picked, by: CGAffineTransform(translationX: 50, y: 20))
        page.putDown(isDone: true)
        #expect(page.canvas.drawing.strokes.count == count)
        #expect(model.drawing(for: key).strokes.count == count)
    }
}
