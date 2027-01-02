//
//  OwnWritingTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Foundation
import PencilKit
import Testing
import Theme
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// The pencil touches words that were writing before: the writing comes back,
/// someone changes it, and it is type again.
@MainActor
@Suite("Changing typed words in my own writing", .serialized)
struct OwnWritingTests {
    private let files: SubjectFiles
    private let subject: Subject

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "own-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func open(_ file: SubjectFile) -> DocumentModel { DocumentModel(file: file, folder: files.writing(on: file, of: subject)) }

    private func stroke(_ corners: [CGPoint], at time: Date) -> PKStroke {
        var points: [CGPoint] = []
        for (from, to) in zip(corners, corners.dropFirst()) {
            for step in 0..<12 {
                let part = CGFloat(step) / 12
                points.append(CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
            }
        }
        points.append(contentsOf: corners.suffix(1))
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points.enumerated().map { number, point in
            PKStrokePoint(
                location: point, timeOffset: Double(number) * 0.001, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }, creationDate: time))
    }

    private func written(_ text: String, at corner: CGPoint, height: CGFloat = 34, after seconds: TimeInterval = -60) -> [PKStroke] {
        let start = Date.now.addingTimeInterval(seconds)
        return Capitals.lines(text, at: corner, height: height).enumerated().map { stroke($1, at: start.addingTimeInterval(Double($0) * 0.1)) }
    }

    private func wait(_ seconds: Double = 25, until isDone: () -> Bool) async throws {
        let end = Date.now.addingTimeInterval(seconds)
        while !isDone(), .now < end { try await Task.sleep(for: .milliseconds(100)) }
    }

    // MARK: Which lines belong to it

    @Test func whatIsAddedBelongsToItAndTheNextLineDoesNot() {
        let area = CGRect(x: 100, y: 100, width: 200, height: 30)
        // Behind it, letter by letter, and far away.
        let behind = [CGRect(x: 330, y: 102, width: 20, height: 28), CGRect(x: 370, y: 104, width: 20, height: 26), CGRect(x: 700, y: 100, width: 20, height: 30)]
        #expect(LateInk.around(area, letter: 28, behind) == [0, 1])
        // The bar of a fraction and what stands below it.
        #expect(LateInk.around(area, letter: 28, [CGRect(x: 110, y: 138, width: 180, height: 2), CGRect(x: 180, y: 145, width: 18, height: 28)]) == [0, 1])
        #expect(LateInk.around(area, letter: 28, [CGRect(x: 100, y: 160, width: 20, height: 28)]).isEmpty)
        #expect(LateInk.around(area, letter: 28, [CGRect(x: 150, y: 105, width: 10, height: 10)]) == [0])
    }

    @Test func whatGoesOnBehindTypeIsPutBehindTheInk() throws {
        let type = CGRect(x: 100, y: 100, width: 80, height: 24)
        #expect(LateInk.goesOn(CGRect(x: 196, y: 96, width: 60, height: 30), behind: type, size: 20))
        #expect(!LateInk.goesOn(CGRect(x: 300, y: 96, width: 60, height: 30), behind: type, size: 20))
        #expect(!LateInk.goesOn(CGRect(x: 196, y: 130, width: 60, height: 30), behind: type, size: 20))
        #expect(!LateInk.goesOn(CGRect(x: 120, y: 96, width: 60, height: 30), behind: type, size: 20))
        let old = PKDrawing(strokes: written("HE", at: CGPoint(x: 500, y: 500))), new = written("L", at: CGPoint(x: 196, y: 96), after: 0)
        let all = try #require(LateInk.joined(new, behind: old, shownIn: type)), ink = InkStroke.strokes(of: old.strokes).bounds
        let place = InkStroke.strokes(of: [try #require(all.last)]).bounds
        #expect(all.count == old.strokes.count + 1)
        #expect(place.minX > ink.maxX && place.minX < ink.maxX + 50)
        #expect((place.height - InkStroke.strokes(of: new).bounds.height).magnitude < 1)
        #expect((place.midY - ink.midY).magnitude < 12)
    }

    // MARK: On a page

    /// "HELLO" as type, with the writing behind it.
    private func page(_ text: TypedText = TypedText(plain: "HELLO")) throws -> (model: DocumentModel, item: PageItem, ink: [PKStroke]) {
        let model = open(try files.createNotebook("Notes", in: subject)), ink = written("HELL", at: CGPoint(x: 200, y: 300))
        model.record(PKDrawing(strokes: ink), for: model.key(of: 0))
        try model.turnIntoType(text, strokes: ink, colour: .blue, on: 0, keeps: false, isChosen: false)
        let item = try #require(model.items(on: 0).first)
        #expect(model.drawing(for: model.key(of: 0)).strokes.isEmpty)
        return (model, item, ink)
    }

    private func add(_ strokes: [PKStroke], to model: DocumentModel) {
        let key = model.key(of: 0)
        model.record(PKDrawing(strokes: model.drawing(for: key).strokes + strokes), for: key)
    }

    @Test func unchangedRestoredInkUsesTheAcceptedTypeAfterReopening() throws {
        let (original, item, _) = try page(TypedText(plain: "Already reviewed"))
        original.bringBackWriting(of: item)
        let key = original.key(of: 0)
        let ink = original.drawing(for: key).strokes
        original.save()
        let model = open(original.file)
        let restored = model.drawing(for: key).strokes
        #expect(restored.map(\.mark) == ink.map(\.mark))
        try #require(restored.count > 1)
        #expect(!model.restoreTypedVersion(of: Array(restored.dropLast()), on: 0))
        let extra = stroke([CGPoint(x: 290, y: 306), CGPoint(x: 294, y: 320)], at: .now)
        add([extra], to: model)
        #expect(!model.restoreTypedVersion(of: restored + [extra], on: 0))
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.history = { _ in undo }
        let strokes = model.drawing(for: key).strokes.filter { $0.mark != extra.mark }
        undo.beginUndoGrouping()
        let restoredType = model.restoreTypedVersion(of: strokes, on: 0)
        undo.endUndoGrouping()
        #expect(restoredType)
        #expect(model.items(on: 0) == [item])
        #expect(model.drawing(for: key).strokes.map(\.mark) == [extra.mark])
        undo.undo()
        #expect(model.items(on: 0).isEmpty)
        #expect(Set(model.drawing(for: key).strokes.map(\.mark)) == Set((restored + [extra]).map(\.mark)))
    }

    @Test func theWritingComesBackAndNothingElseChanges() throws {
        let (model, item, ink) = try page(), key = model.key(of: 0), dot = stroke([CGPoint(x: 220, y: 310), CGPoint(x: 221, y: 311)], at: .now)
        model.setLiveType(true)
        add([dot], to: model)
        #expect(model.reopen(item, without: dot))
        #expect(model.items(on: 0).isEmpty)
        #expect(model.drawing(for: key).strokes.count == ink.count, "without the dot")
        #expect(model.framed?.page == 0, "it is shown what is open")
        let live = try #require(model.liveType)
        #expect(live.rows(on: 0, isNewest: true).isEmpty, "nobody changed it")
        // Someone touches something else.
        live.leave()
        #expect(model.items(on: 0) == [item])
        #expect(model.drawing(for: key).strokes.isEmpty)
        #expect(model.framed == nil)
    }

    @Test func onlyTheChangedWritingIsReadAgain() throws {
        let (model, item, ink) = try page()
        model.setLiveType(true)
        #expect(model.reopen(item))
        let live = try #require(model.liveType)
        let more = written("O", at: CGPoint(x: 330, y: 300), after: 1) + written("L", at: CGPoint(x: 325, y: 300), after: 2)
        let far = written("MAN", at: CGPoint(x: 200, y: 900), after: 3)
        add(more + far, to: model)
        let rows = live.rows(on: 0, isNewest: true)
        #expect(rows.map(\.strokes.count) == [ink.count + more.count, far.count])
        #expect(rows.first?.open == item.id && rows.first?.isNewest == false)
        #expect(rows.last?.open == nil && rows.last?.isNewest == true)
        // With a part of it rubbed out it is read again too.
        model.record(PKDrawing(strokes: Array(ink.dropLast())), for: model.key(of: 0))
        #expect(live.rows(on: 0, isNewest: true).map(\.strokes.count) == [ink.count - 1])
    }

    /// Also for someone who does not want all writing as type.
    @Test func itWorksWhenNewWritingStaysAsItIs() throws {
        let (model, item, ink) = try page()
        #expect(model.liveType == nil)
        #expect(model.reopen(item))
        let live = try #require(model.liveType), more = written("L", at: CGPoint(x: 325, y: 300), after: 1)
        add(more + written("MAN", at: CGPoint(x: 200, y: 900), after: 2), to: model)
        #expect(live.rows(on: 0, isNewest: true).map(\.strokes.count) == [ink.count + more.count])
    }

    @Test func itTakesTheSamePlaceAgain() throws {
        let (model, item, ink) = try page()
        var large = item
        large.text?.size = 32
        model.change(large)
        let old = try #require(model.items(on: 0).first)
        #expect(model.reopen(old))
        let all = ink + written("L", at: CGPoint(x: 325, y: 300), after: 1), before = PKDrawing(strokes: ink).bounds
        add(Array(all.dropFirst(ink.count)), to: model)
        var text = TypedText(plain: "HELLO MAN")
        text.size = 32
        let id = try model.close(old, with: text, writing: all, before: before), new = try #require(model.items(on: 0).first)
        #expect(id == old.id && new.text?.plain == "HELLO MAN" && new.colour == old.colour)
        #expect((new.rect.minX - old.rect.minX).magnitude < 1 && (new.rect.minY - old.rect.minY).magnitude < 1)
        #expect(new.rect.width > old.rect.width)
        #expect(model.drawing(for: model.key(of: 0)).strokes.isEmpty)
        #expect(model.writing(of: new)?.strokes.count == all.count)
        // It is there already, so nothing comes twice.
        #expect(try model.close(old, with: text, writing: all, before: before) == nil)
        #expect(model.items(on: 0).count == 1)
    }

    @Test func undoGivesBackTheWordsWithoutTheDot() throws {
        let (model, item, _) = try page(), key = model.key(of: 0), dot = stroke([CGPoint(x: 220, y: 310), CGPoint(x: 221, y: 311)], at: .now)
        model.setLiveType(true)
        add([dot], to: model)
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.history = { _ in undo }
        undo.beginUndoGrouping()
        #expect(model.reopen(item, without: dot))
        undo.endUndoGrouping()
        undo.undo()
        #expect(model.items(on: 0) == [item])
        #expect(model.drawing(for: key).strokes.isEmpty)
        #expect(model.framed == nil, "it is not open any more")
        model.history = nil
        model.liveType?.leave()
        #expect(model.items(on: 0) == [item])
    }

    @Test func wordsFromTheKeyboardHaveNoWriting() throws {
        let model = open(try files.createNotebook("Notes", in: subject))
        model.addWords("one two", at: PageSpot(page: 0, point: CGPoint(x: 400, y: 400)))
        #expect(!model.reopen(try #require(model.items(on: 0).first)))
        #expect(model.items(on: 0).count == 1)
    }

    /// The eraser on a formula: first the writing, and then only what it
    /// touches there.
    @Test func theEraserNeverTakesAWholeFormulaOfMine() throws {
        let formula = TypedText.Formula(tex: "x^2", file: "f.pdf", size: CGSize(width: 60, height: 20), depth: 4)
        var line = TypedText.Line(style: .text)
        line.parts = [.init(text: "so "), .init(formula)]
        var text = TypedText(plain: "")
        text.lines = [line]
        #expect(text.allWords.map(text.isFormula) == [false, true])
        let (model, item, ink) = try page(text), y = item.rect.minY + PageItem.padding + 10
        let left = item.rect.minX + PageItem.padding
        model.rubOut(Rubber([CGPoint(x: left + 50, y: y)], radius: 6), on: 0, tookInk: false)
        #expect(model.items(on: 0).isEmpty)
        #expect(model.drawing(for: model.key(of: 0)).strokes.count == ink.count)
        model.liveType?.leave()
        // A word goes at once, as before.
        model.rubOut(Rubber([CGPoint(x: left + 4, y: y)], radius: 3), on: 0, tookInk: false)
        #expect(model.items(on: 0).first?.text?.lines.first?.parts.contains { $0.formula != nil } == true)
        #expect(model.items(on: 0).first?.text?.allWords.count == 1)
    }

    // MARK: In a box of a map

    /// A box with a formula that was written, and words below it.
    private func map() throws -> (model: DocumentModel, map: MapModel, id: UUID, ink: [PKStroke]) {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map)
        map.pen.scale = 1
        let ink = written("HELL", at: CGPoint(x: 4000, y: 4000)), file = try MapWritten.file(ink, in: model.folder)
        map.change { map in
            var box = MapBox(title: "Name")
            box.parts = [
                MapPart(.formula(tex: "x^2", file: "f.pdf"), size: CGSize(width: 120, height: 30), written: file), MapPart(.words(TypedText(plain: "below it"))),
            ]
            box.room = CGSize(width: 360, height: 220)
            _ = map.add(box, under: map.middle.id)
        }
        return (model, map, try #require(map.map.boxes.last?.id), ink)
    }

    private func place(of part: Int, in id: UUID, _ map: MapModel) throws -> CGRect {
        let rect = try #require(map.plan.rects[id]), parts = try #require(map.map[id]?.parts)
        return try #require(map.artist.boxes[id]?.place(of: parts[part].id)).offsetBy(dx: rect.minX, dy: rect.minY)
    }

    @Test func aPartOfABoxIsWritingAgain() throws {
        let (model, map, id, ink) = try map(), key = model.key(of: 0), before = try #require(map.map[id]), rect = try #require(map.plan.rects[id])
        let place = try place(of: 0, in: id, map), point = CGPoint(x: place.minX + 20, y: place.midY)
        let words = try self.place(of: 1, in: id, map)
        #expect(map.pen.written(at: CGPoint(x: words.midX, y: words.midY)) == nil, "typed with the keyboard")
        #expect(map.pen.written(at: CGPoint(x: rect.midX, y: rect.minY + 8)) == nil, "its name")
        let found = try #require(map.pen.written(at: point))
        #expect(found.part == before.parts[0].id && found.box == id)
        #expect(map.pen.reopen(found.part, in: found.box))
        // The ink lies where the part was, and what is below it makes room.
        let area = model.drawing(for: key).bounds, open = try self.place(of: 0, in: id, map)
        #expect(model.drawing(for: key).strokes.count == ink.count)
        #expect(open.insetBy(dx: -3, dy: -3).contains(area), "\(area) in \(open)")
        #expect(try self.place(of: 1, in: id, map).minY >= open.maxY)
        #expect(map.plan.rects[id]?.insetBy(dx: -3, dy: -3).contains(area) == true)
        #expect(map.pen.written(at: CGPoint(x: area.midX, y: area.midY)) == nil, "it is open already")
        // Someone touches something else, and all is as before.
        map.pen.leave()
        #expect(map.map[id]?.parts == before.parts)
        #expect(model.drawing(for: key).strokes.isEmpty)
    }

    @Test func whatIsChangedInABoxIsReadAgain() async throws {
        let (model, map, id, ink) = try map(), key = model.key(of: 0), before = try #require(map.map[id])
        #expect(map.pen.reopen(before.parts[0].id, in: id))
        let area = model.drawing(for: key).bounds
        add(written("O", at: .zero, after: 1) + written("L", at: CGPoint(x: area.maxX + 6, y: area.minY), after: 1), to: model)
        map.pen.inkChanged()
        map.pen.leave()
        try await wait { map.map[id]?.parts.first?.open == nil }
        let after = try #require(map.map[id])
        #expect(after.parts.last == before.parts.last, "what is below it stays")
        #expect(after.parts.count >= 2 && after.parts.first?.content != before.parts.first?.content)
        #expect(after.parts.first?.ink(in: model.folder)?.strokes.count ?? 5 == ink.count + 1)
        #expect(model.drawing(for: key).strokes.isEmpty)
        #expect(after.title == before.title)
    }

    @Test func theEraserBringsBackTheWritingInABoxFirst() throws {
        let (model, map, id, ink) = try map(), place = try place(of: 0, in: id, map)
        #expect(map.pen.rubOut(Rubber([CGPoint(x: place.minX + 20, y: place.midY), CGPoint(x: place.minX + 60, y: place.midY)], radius: 5), isDone: false))
        #expect(map.map[id]?.parts.count == 2)
        #expect(map.map[id]?.parts.first?.open != nil)
        #expect(model.drawing(for: model.key(of: 0)).strokes.count == ink.count)
        // Closed like this, nothing was changed.
        model.putAway()
        #expect(map.map[id]?.parts.first?.open == nil)
        #expect(model.drawing(for: model.key(of: 0)).strokes.isEmpty)
    }

    /// The app can end while a part is open.
    @Test func anOpenPartIsClosedTheNextTime() throws {
        let (model, map, id, _) = try map(), part = try #require(map.map[id]?.parts.first?.id)
        #expect(map.pen.reopen(part, in: id))
        model.save()
        let again = open(model.file), other = try #require(again.map)
        #expect(other.map[id]?.parts.first?.open != nil)
        other.pen.opened()
        #expect(other.map[id]?.parts.first?.open == nil)
        #expect(again.drawing(for: again.key(of: 0)).strokes.isEmpty)
    }
}
