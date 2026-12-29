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
