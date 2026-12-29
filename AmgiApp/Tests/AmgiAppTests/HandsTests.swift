//
//  HandsTests.swift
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

/// Fingers pick things up, move them and change their size.
@MainActor
@Suite("Hands on a page", .serialized)
struct HandsTests {
    private let files: SubjectFiles
    private let subject: Subject
    private let screen = CGSize(width: 1000, height: 700)
    private let rect = CGRect(x: 300, y: 200, width: 200, height: 100)

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "hands-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
    }

    private func hold(_ points: [CGPoint], isChosen: Bool = false, corners: [PageItem.Corner] = PageItem.Corner.allCases) -> Grip.Hold? {
        .at(points, rect, isChosen: isChosen, corners: corners, screen: screen)
    }

    private func open(_ file: SubjectFile) -> DocumentModel { DocumentModel(file: file, folder: files.writing(on: file, of: subject)) }

    private func stroke(_ points: [CGPoint], at time: Date = .now) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points.enumerated().map { number, point in
            PKStrokePoint(
                location: point, timeOffset: Double(number) * 0.001, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }, creationDate: time))
    }

    // MARK: What the fingers mean

    @Test func aThingIsPickedUpAfterAMoment() throws {
        let start = CGPoint(x: 400, y: 250)
        var grip = Grip(try #require(hold([start])), at: [start])
        #expect(grip.move(to: [CGPoint(x: 404, y: 252)]) == .wait)
        #expect(grip.held() == .start)
        #expect(grip.part == .whole)
        #expect(grip.move(to: [CGPoint(x: 460, y: 290)]) == .change)
        #expect(grip.move == CGSize(width: 60, height: 40))
        #expect(grip.hasMoved)
    }

    @Test func whoeverScrollsPicksNothingUp() throws {
        let start = CGPoint(x: 400, y: 250)
        var grip = Grip(try #require(hold([start])), at: [start])
        #expect(grip.move(to: [CGPoint(x: 400, y: 280)]) == .fail)
        #expect(hold([CGPoint(x: 100, y: 100)]) == nil)
    }

    @Test func whatIsChosenFollowsAtOnce() throws {
        let start = CGPoint(x: 400, y: 250)
        var grip = Grip(try #require(hold([start], isChosen: true)), at: [start])
        #expect(grip.move(to: [CGPoint(x: 420, y: 250)]) == .start)
        #expect(grip.part == .whole)
        // At its corner only the size changes.
        let corner = CGPoint(x: 504, y: 303), other = try #require(hold([corner], isChosen: true))
        #expect(other.corner == .bottomRight)
        var size = Grip(other, at: [corner])
        #expect(size.move(to: [CGPoint(x: 540, y: 330)]) == .start)
        #expect(size.part == .corner(.bottomRight))
        // Beside it the paper scrolls.
        let beside = CGPoint(x: 400, y: 330), near = try #require(hold([beside], isChosen: true))
        #expect(near.isBeside)
        var none = Grip(near, at: [beside])
        #expect(none.move(to: [CGPoint(x: 400, y: 360)]) == .fail)
    }

    @Test func twoFingersMakeItLargerAndSmaller() throws {
        let points = [CGPoint(x: 350, y: 250), CGPoint(x: 450, y: 250)]
        var grip = Grip(try #require(hold(points)), at: points)
        #expect(grip.move(to: [CGPoint(x: 349, y: 250), CGPoint(x: 451, y: 250)]) == .wait)
        #expect(grip.move(to: [CGPoint(x: 300, y: 250), CGPoint(x: 500, y: 250)]) == .start)
        #expect(grip.part == .both)
        #expect(grip.factor == 2)
        #expect(grip.move(to: [CGPoint(x: 375, y: 250), CGPoint(x: 425, y: 250)]) == .change)
        #expect(grip.factor == 0.5)
        // One finger on it and one far away mean the paper.
        #expect(hold([CGPoint(x: 400, y: 250), CGPoint(x: 800, y: 600)]) == nil)
        // What covers the screen is no thing to pinch, unless it is chosen.
        let large = CGRect(x: 0, y: 0, width: 900, height: 600)
        #expect(Grip.Hold.at(points, large, isChosen: false, corners: [], screen: screen) == nil)
        #expect(Grip.Hold.at(points, large, isChosen: true, corners: [], screen: screen)?.takesTwo == true)
    }

    @Test func aSecondFingerHelpsTheFirst() throws {
        let start = CGPoint(x: 350, y: 250), both = [CGPoint(x: 380, y: 250), CGPoint(x: 480, y: 250)]
        var grip = Grip(try #require(hold([start])), at: [start])
        #expect(grip.held() == .start)
        #expect(grip.move(to: [both[0]]) == .change)
        #expect(grip.add(both, hold(both)) == .change)
        #expect(grip.part == .both && grip.turn == 1)
        #expect(grip.factor == 1 && !grip.hasMoved)
        // One that lands somewhere else means nothing.
        var other = Grip(try #require(hold([start])), at: [start])
        #expect(other.held() == .start)
        #expect(other.add([start, CGPoint(x: 900, y: 600)], nil) == nil)
        #expect(other.part == .whole)
    }

    @Test func thePaperMovesOnlyAtTheEdge() {
        let seen = CGRect(x: 100, y: 100, width: 800, height: 600)
        #expect(PageHands.speed(at: CGPoint(x: 500, y: 400), in: seen) == .zero)
        #expect(PageHands.speed(at: CGPoint(x: 110, y: 400), in: seen).x < -5)
        #expect(PageHands.speed(at: CGPoint(x: 500, y: 699), in: seen).y > 5)
    }

    // MARK: Things

    @Test func letterAndNoteGrowTogether() {
        let page = CGRect(x: 0, y: 0, width: 1000, height: 1414)
        let note = PageItem(page: 0, rect: CGRect(x: 100, y: 100, width: 240, height: 240), content: .note(TypedText(plain: "ask")))
        let large = note.scaled(by: 1.5, on: page)
        #expect((large.rect.width - 360).magnitude < 0.5)
        let before: Double = Double(note.text?.size ?? 0), after: Double = Double(large.text?.size ?? 0)
        #expect((after - before * 1.5).magnitude < 0.01)
        #expect((large.rect.midX - note.rect.midX).magnitude < 0.5)
        // Never so small that nobody can catch it, nor beyond the paper.
        #expect(note.scaled(by: 0.001, on: page).rect.width >= 20)
        #expect(page.insetBy(dx: -0.5, dy: -0.5).contains(note.scaled(by: 100, on: page).rect))
    }

    @Test func whatLiesOnANoteGoesWithIt() throws {
        let model = open(try files.createNotebook("Notes", in: subject)), key = model.key(of: 0)
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 300, y: 300)))
        model.endTyping()
        let note = try #require(model.items(on: 0).first)
        let on = stroke([CGPoint(x: note.rect.midX, y: note.rect.midY), CGPoint(x: note.rect.midX + 30, y: note.rect.midY + 10)])
        let beside = stroke([CGPoint(x: note.rect.maxX + 60, y: 300), CGPoint(x: note.rect.maxX + 90, y: 310)])
        model.record(PKDrawing(strokes: [on, beside]), for: key)
        let load = model.load(on: note)
        #expect(load.ink == [0])
        let moved = note.moved(by: CGSize(width: 100, height: 200), on: CGRect(x: 0, y: 0, width: 1000, height: 1414))
        model.change(moved, with: load)
        let ink = model.drawing(for: key).strokes
        #expect((ink[0].renderBounds.midX - on.renderBounds.midX - 100).magnitude < 0.5)
        #expect((ink[0].renderBounds.midY - on.renderBounds.midY - 200).magnitude < 0.5)
        #expect(ink[1].renderBounds == beside.renderBounds)
        // Without the note nobody knows what was written on it.
        model.delete(try #require(model.items(on: 0).first))
        #expect(model.items(on: 0).isEmpty)
        #expect(model.drawing(for: key).strokes.count == 1)
    }

    @Test func aNewNoteCoversNothing() {
        let taken = [CGRect(x: 380, y: 380, width: 300, height: 200)], page = CGSize(width: 2000, height: 2000)
        let free = DocumentModel.free(CGRect(x: 400, y: 400, width: 240, height: 240), among: taken, on: page)
        #expect(!free.intersects(taken[0]))
        #expect(CGRect(origin: .zero, size: page).contains(free))
        let same = CGRect(x: 1200, y: 1200, width: 240, height: 240)
        #expect(DocumentModel.free(same, among: taken, on: page) == same)
    }

    // MARK: Boxes

    @Test func aBoxGetsTheSizeSomeoneWants() throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map), undo = UndoManager()
        map.change { map in
            var box = MapBox(title: "Bellman")
            box.parts = [MapPart(.words(TypedText(plain: "the value of a state is what comes now and what comes later")))]
            _ = map.add(box, under: map.middle.id)
        }
        let id = try #require(map.map.boxes.last?.id), before = try #require(map.plan.rects[id])
        undo.groupsByEvent = false
        model.history = { _ in undo }
        undo.beginUndoGrouping()
        let room = CGSize(width: before.width + 160, height: before.height + 90)
        map.resize(id, to: CGRect(origin: before.origin, size: room), room: room)
        undo.endUndoGrouping()
        let after = try #require(map.plan.rects[id])
        #expect((after.width - room.width).magnitude < 1 && (after.height - room.height).magnitude < 1)
        #expect(map.map[id]?.isSized == true)
        undo.undo()
        #expect(map.plan.rects[id]?.size == before.size)
        #expect(map.map[id]?.isSized != true)
        // Without a group open, this way back takes nothing more.
        model.history = nil
        // It is never too small for what is in it.
        map.resize(id, to: CGRect(origin: before.origin, size: CGSize(width: 10, height: 10)), room: CGSize(width: 10, height: 10))
        let least = try #require(map.plan.rects[id])
        #expect(least.width >= 40 && least.height >= 40)
        map.fitSize([id])
        #expect(map.map[id]?.isSized != true)
    }

    @Test func byHandABoxStaysWhereItsCornerIs() throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map)
        map.change { _ = $0.add(MapBox(title: "Bellman"), under: $0.middle.id) }
        map.setTidy(false)
        let id = try #require(map.map.boxes.last?.id), before = try #require(map.plan.rects[id])
        let room = CGSize(width: before.width + 200, height: before.height + 120)
        map.resize(id, to: CGRect(origin: before.origin, size: room), room: room)
        let after = try #require(map.plan.rects[id])
        #expect((after.minX - before.minX).magnitude < 1 && (after.minY - before.minY).magnitude < 1)
        #expect((after.width - room.width).magnitude < 1)
    }

    /// By hand a box that becomes larger never lies over another one.
    @Test func theOthersMakeWayForALargerBox() throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map), undo = UndoManager()
        map.change { map in
            for title in ["Bellman", "Return", "Policy"] { _ = map.add(MapBox(title: title), under: map.middle.id) }
            _ = map.add(MapBox(title: "Discount"), under: map.boxes[2].id)
        }
        map.setTidy(false)
        let ids = map.map.boxes.map(\.id), before = map.plan.rects, first = try #require(before[ids[1]]), below = try #require(before[ids[2]])
        let last = try #require(before[ids[3]])
        // What is written beside a box goes with it.
        let line = Capitals.lines("I", at: CGPoint(x: last.minX + 10, y: last.maxY + 14), height: 20).map { stroke($0) }
        model.record(PKDrawing(strokes: line), for: model.key(of: 0))
        undo.groupsByEvent = false
        model.history = { _ in undo }
        undo.beginUndoGrouping()
        let room = CGSize(width: first.width + 40, height: first.height + 150)
        map.resize(ids[1], to: CGRect(origin: first.origin, size: room), room: room)
        undo.endUndoGrouping()

        let after = map.plan.rects
        for one in ids { for other in ids where other != one {
            let a = try #require(after[one]), b = try #require(after[other])
            #expect(!a.insetBy(dx: 2, dy: 2).intersects(b.insetBy(dx: 2, dy: 2)), "\(map.map[one]?.title ?? "") lies over \(map.map[other]?.title ?? "")")
        } }
        let middle = try #require(after[ids[0]]), moved = try #require(after[ids[2]])
        #expect((middle.midX - map.map.center.x).magnitude < 1)
        #expect(moved.minY > below.minY + 20 && (moved.minX - below.minX).magnitude < 1)
        let ink = try #require(map.ink.first), old = try #require(line.first)
        let lastMoved = try #require(after[ids[3]])
        #expect((ink.renderBounds.minY - old.renderBounds.minY - (lastMoved.minY - last.minY)).magnitude < 1.5, "\(old.renderBounds) \(ink.renderBounds), before \(ids.map { before[$0] ?? .null }), after \(ids.map { after[$0] ?? .null })")
        undo.undo()
        #expect(map.plan.rects[ids[2]] == below)
        model.history = nil
    }

    /// Under the pen nothing moves. The others make way when it rests.
    @Test func nothingMovesWhileSomeoneWrites() throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map)
        map.change { map in for title in ["Bellman", "Return"] { _ = map.add(MapBox(title: title), under: map.middle.id) } }
        map.setTidy(false)
        let ids = map.map.boxes.map(\.id), first = try #require(map.plan.rects[ids[1]]), below = try #require(map.plan.rects[ids[2]])
        map.grow(ids[1]) { $0.makeRoom(for: CGRect(x: first.minX, y: first.minY, width: first.width, height: first.height + 120), in: ids[1], first) }
        #expect(map.isCrowded)
        #expect(map.plan.rects[ids[2]] == below)
        map.makeWay()
        #expect(!map.isCrowded)
        let moved = try #require(map.plan.rects[ids[2]]), large = try #require(map.plan.rects[ids[1]])
        #expect(moved.minY >= large.maxY && moved.minX == below.minX)
    }

    /// A copy of a box has everything that is in it, below it and between it,
    /// and files of its own.
    @Test func aBranchCanBeDuplicatedAndPasted() throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map), derivation = UUID()
        let picture = try model.folder.addItemFile(Data("picture".utf8), kind: "picture", type: "jpg")
        try model.folder.save(PKDrawing(strokes: Capitals.lines("HI", at: CGPoint(x: 40, y: 40), height: 30).map { stroke($0) }).dataRepresentation(), for: .derivation(derivation))
        map.change { map in
            var box = MapBox(title: "Bellman")
            box.parts = [MapPart(.picture(file: picture, source: nil), size: CGSize(width: 80, height: 60)), MapPart(.derivation(id: derivation, title: "Proof", source: nil))]
            box.cards = [7]
            let top = map.add(box, under: map.middle.id), one = map.add(MapBox(title: "Return"), under: top), two = map.add(MapBox(title: "Discount"), under: top)
            _ = map.connect(one, two)
            _ = map.add(MapBox(title: "Policy"), under: map.middle.id)
        }
        let first = try #require(map.map.boxes.first { $0.title == "Bellman" })
        map.choose([first.id])
        try map.duplicateChosen()

        #expect(map.map.children(of: map.map.middle.id).map(\.title) == ["Bellman", "Bellman", "Policy"])
        let copy = map.map.children(of: map.map.middle.id)[1]
        #expect(copy.id != first.id && copy.cards.isEmpty && copy.colourName == map.map[first.id]?.colourName)
        #expect(map.map.children(of: copy.id).map(\.title) == ["Return", "Discount"])
        #expect(map.map.lines.count == 2)
        #expect(map.chosen == [copy.id])
        // Another picture file, and another paper for the derivation.
        #expect(Set(copy.files).isDisjoint(with: first.files) && copy.files.count == first.files.count)
        for file in copy.files { #expect(FileManager.default.fileExists(atPath: model.folder.url.appending(path: file).path)) }

        // On another map it is a branch of the middle, or of the chosen box.
        let other = open(try files.createMap("Other", in: subject) { _ in }), target = try #require(other.map)
        var packed = MapCopy([first.id], of: map.map)
        try packed.pack(from: model.folder)
        #expect(packed.isWhole)
        #expect(packed.words == "Bellman\n\tProof\n\tReturn\n\tDiscount")
        try target.paste(try JSONDecoder().decode(MapCopy.self, from: JSONEncoder().encode(packed)))
        #expect(target.map.rows(all: true).map(\.box.title) == ["Other", "Bellman", "Return", "Discount"])
        for file in target.map.boxes.flatMap(\.files) { #expect(FileManager.default.fileExists(atPath: other.folder.url.appending(path: file).path)) }
    }

    @Test func inkOnANoteBecomesNoBox() async throws {
        let model = open(try files.createMap("Value", in: subject) { _ in }), map = try #require(model.map), key = model.key(of: 0)
        map.pen.scale = 1
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: map.map.center.x + 500, y: map.map.center.y + 300)))
        model.endTyping()
        let note = try #require(model.items(on: 0).first)
        let lines = Capitals.lines("HELLO", at: CGPoint(x: note.rect.minX + 20, y: note.rect.minY + 60), height: 30)
        let now = Date.now.addingTimeInterval(0.01)
        model.record(PKDrawing(strokes: lines.enumerated().map { stroke($1, at: now.addingTimeInterval(Double($0) * 0.01)) }), for: key)
        map.pen.inkChanged()
        try await Task.sleep(for: .milliseconds(400))
        map.pen.finish()
        try await Task.sleep(for: .seconds(4))
        #expect(map.map.boxes.count == 1)
        #expect(model.drawing(for: key).strokes.count == lines.count)
    }

    @Test func aHeldNoteMovesOnTheScreenAndItsInkIsSafe() throws {
        let model = open(try files.createNotebook("Notes", in: subject)), key = model.key(of: 0)
        model.addNote(at: PageSpot(page: 0, point: CGPoint(x: 300, y: 300)))
        model.endTyping()
        let note = try #require(model.items(on: 0).first)
        model.record(PKDrawing(strokes: [stroke([CGPoint(x: note.rect.midX, y: note.rect.midY), CGPoint(x: note.rect.midX + 30, y: note.rect.midY + 9)])]), for: key)
        let view = DocumentPagesView(model: model, content: DocumentPages.Content(
            layout: model.layout, index: model.index, openDerivation: nil, isLooping: false, mode: model.mode,
            liftedCovers: [], target: nil, allowsFinger: false, accent: .blue
        ))
        view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1400)
        view.layoutIfNeeded()
        let page = try #require(view.pages[0])
        #expect(page.canvas.drawing.strokes.count == 1)
        page.pickUp(model.load(on: note))
        #expect(page.canvas.drawing.strokes.isEmpty)
        #expect(model.drawing(for: key).strokes.count == 1, "it is only not on the canvas")
        page.canvasViewDrawingDidChange(page.canvas)
        #expect(model.drawing(for: key).strokes.count == 1)
        page.carry(CGAffineTransform(translationX: 40, y: 0))
        page.putDown()
        #expect(page.canvas.drawing.strokes.count == 1)
    }
}
