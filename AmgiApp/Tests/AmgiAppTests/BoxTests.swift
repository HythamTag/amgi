//
//  BoxTests.swift
//  AmgiAppTests
//

import CoreGraphics
import Foundation
@testable import Handwriting
import PencilKit
@testable import SubjectsFeature
import Testing
import Theme
import UIKit

/// What someone does with one box of a map: draw it, scratch it out, put
/// something into it, and change the order in it.
@Suite("One box of a map", .serialized)
@MainActor
struct BoxTests {
    private let files: SubjectFiles
    private let subject: Subject
    private let model: DocumentModel
    private let map: MapModel

    init() throws {
        files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "box-\(UUID().uuidString)", directoryHint: .isDirectory))
        subject = try files.create("Robots")
        let file = try files.createMap("Value", in: subject) { _ in }
        model = DocumentModel(file: file, folder: files.writing(on: file, of: subject))
        map = try #require(model.map)
        map.pen.scale = 1
    }

    private func way(_ corners: [(CGFloat, CGFloat)]) -> [CGPoint] {
        var points: [CGPoint] = []
        for (from, to) in zip(corners, corners.dropFirst()) {
            let steps = max(Int(hypot(to.0 - from.0, to.1 - from.1) / 3), 1)
            for step in 0..<steps {
                let part = CGFloat(step) / CGFloat(steps)
                points.append(CGPoint(x: from.0 + (to.0 - from.0) * part, y: from.1 + (to.1 - from.1) * part))
            }
        }
        return points + corners.suffix(1).map { CGPoint(x: $0.0, y: $0.1) }
    }

    /// With this many strokes from side to side.
    private func scribble(_ rect: CGRect, strokes: Int, hasEdges: Bool = true) -> Scribble? {
        let corners = (0...strokes).map { number in
            (number.isMultiple(of: 2) ? rect.minX : rect.maxX, rect.minY + rect.height * CGFloat(number) / CGFloat(strokes))
        }
        return InkStroke(points: way(corners)).flatMap { Scribble($0, hasEdges: hasEdges) }
    }

    private func words(_ text: String) -> MapPart { MapPart(.words(TypedText(plain: text))) }

    private func texts(_ id: UUID) -> [String] {
        map.map[id]?.parts.compactMap { part in if case .words(let text) = part.content { text.plain } else { nil } } ?? []
    }

    /// Two boxes that stand where someone put them.
    private func two() -> (UUID, UUID) {
        var first = UUID(), second = UUID()
        let start = CGPoint(x: map.map.center.x + 240, y: map.map.center.y)
        map.change {
            $0.isTidy = false
            first = $0.draw(CGRect(x: start.x, y: start.y, width: 240, height: 200))
            second = $0.draw(CGRect(x: start.x + 400, y: start.y, width: 240, height: 200))
        }
        return (first, second)
    }

    // MARK: Drawing one

    @Test func howExactlyABoxIsDrawnIsForThePersonToSay() {
        let exact = way([(0, 0), (300, 4), (296, 160), (4, 156), (2, 6)])
        for care in BoxCare.allCases { #expect(DrawnBox.rect(of: [exact], scale: 1, care: care) != nil, "\(care)") }
        // Someone lifts the pen long before the corner.
        let open = way([(0, 80), (3, 0), (300, 5), (297, 160), (120, 157)])
        #expect(DrawnBox.rect(of: [open], scale: 1, care: .easy) != nil)
        #expect(DrawnBox.rect(of: [open], scale: 1, care: .normal) == nil)
        // A letter is none in any of them.
        let letter = way([(0, 0), (0, 60), (40, 60)])
        for care in BoxCare.allCases { #expect(DrawnBox.rect(of: [letter], scale: 1, care: care) == nil) }
    }

    // MARK: Scratching out

    @Test func threeStrokesOverAnEdgeAreEnough() throws {
        let box = CGRect(x: 200, y: 200, width: 300, height: 200), pen = MapPen(boxes: [UUID(): box], scale: 1)
        let over = try #require(scribble(CGRect(x: 440, y: 240, width: 130, height: 60), strokes: 3))
        #expect(!over.isStrong && pen.boxes(below: over).count == 1)
        // Inside it is about what is in there, however much of it.
        let inside = try #require(scribble(CGRect(x: 230, y: 230, width: 200, height: 80), strokes: 8))
        #expect(inside.isStrong && pen.boxes(below: inside).isEmpty)
        #expect(scribble(CGRect(x: 440, y: 240, width: 130, height: 60), strokes: 3, hasEdges: false) == nil)
        // Beside it is about nothing.
        let beside = try #require(scribble(CGRect(x: 560, y: 240, width: 130, height: 60), strokes: 8))
        #expect(pen.boxes(below: beside).isEmpty)
    }

    @Test func itShowsWhatGoesBeforeItGoes() throws {
        let (first, _) = two(), rect = try #require(map.plan.rects[first])
        let over = try #require(scribble(CGRect(x: rect.maxX - 60, y: rect.minY + 40, width: 120, height: 60), strokes: 8))
        #expect(map.pen.doomed(by: over, []) == [.area(rect)])
        let nothing = try #require(scribble(CGRect(x: rect.minX, y: rect.maxY + 200, width: 120, height: 60), strokes: 8))
        #expect(map.pen.doomed(by: nothing, []).isEmpty)
    }

    // MARK: Into it

    @Test func whatIsNewGoesIntoTheChosenBox() throws {
        let (first, second) = two()
        #expect(map.target == nil)
        map.chosen = [second]
        #expect(map.target?.id == second)
        map.add([words("Bias")], to: second)
        map.add([words("Variance")], to: second)
        #expect(texts(second) == ["Bias", "Variance"] && texts(first).isEmpty)
        map.chosen = [first, second]
        #expect(map.target == nil, "with two of them nobody knows which one")
        map.chosen = [second]
        map.isRead = true
        #expect(map.target == nil)
    }

    @Test func aBoxIsAsHighAsWhatIsInIt() throws {
        let (first, _) = two(), before = try #require(map.plan.rects[first])
        map.add([words("Bias")], to: first)
        let small = try #require(map.plan.rects[first])
        #expect(small.height < before.height && small.width < before.width && (small.minX - before.minX).magnitude < 1)
        #expect((small.minY - before.minY).magnitude < 1)
        map.add((0..<9).map { words("Line \($0)") }, to: first)
        #expect(try #require(map.plan.rects[first]).height > small.height + 100)
        // Until someone says how large it is.
        let room = CGSize(width: 300, height: 700)
        map.resize(first, to: CGRect(origin: small.origin, size: room), room: room)
        map.fit([first])
        #expect((try #require(map.plan.rects[first]).height - 700).magnitude < 1)
    }

    /// As wide as what is in it too, and one button for that.
    @Test func aBoxFitsItsContentInBothWays() throws {
        let (first, second) = two()
        map.add([words("Bias")], to: first)
        let small = try #require(map.plan.rects[first])
        #expect(small.width < 200 && !map.canFit([first]))
        // Someone wants it larger: it stays so, and there is a way back.
        let room = CGSize(width: 420, height: 300)
        map.resize(first, to: CGRect(origin: small.origin, size: room), room: room)
        map.fit([first], isDone: true)
        #expect(abs((map.plan.rects[first]?.width ?? 0) - 420) < 1 && map.canFit([first]))
        map.fitSize([first])
        let after = try #require(map.plan.rects[first])
        #expect(abs(after.width - small.width) < 1 && abs(after.height - small.height) < 1 && map.map[first]?.isSized != true)
        // An empty one is as large as it was drawn: that is room to write.
        #expect(!map.canFit([second]))
        map.fitSize([second])
        #expect(abs((map.plan.rects[second]?.width ?? 0) - 240) < 1)
    }

    /// At its left side the right one stays where it is, by hand.
    @Test func aBoxGrowsToTheLeft() throws {
        let (first, _) = two(), before = try #require(map.plan.rects[first])
        let new = CGRect(x: before.minX - 80, y: before.minY, width: before.width + 80, height: before.height)
        map.resize(first, to: new, room: new.size)
        let after = try #require(map.plan.rects[first])
        #expect(abs(after.maxX - before.maxX) < 1 && abs(after.minX - new.minX) < 1 && abs(after.minY - before.minY) < 1)
    }

    // MARK: Its parts

    @Test func partsChangeTheirOrderAndGoOut() throws {
        let (first, second) = two()
        map.add([words("One"), words("Two"), words("Three")], to: first)
        let one = try #require(map.map[first]?.parts.first?.id)
        map.movePart(one, of: first, to: .place(2))
        #expect(texts(first) == ["Two", "Three", "One"])
        map.movePart(one, of: first, to: .onto(second))
        #expect(texts(first) == ["Two", "Three"] && texts(second) == ["One"])
        let two = try #require(map.map[first]?.parts.first?.id), count = map.map.boxes.count
        map.movePart(two, of: first, to: .out(CGPoint(x: map.map.center.x - 700, y: map.map.center.y + 300)))
        let new = try #require(map.chosen.first)
        #expect(map.map.boxes.count == count + 1 && texts(new) == ["Two"] && texts(first) == ["Three"])
        #expect((try #require(map.plan.rects[new]).minX - (map.map.center.x - 700)).magnitude < 2)
        // Someone who only reads changes nothing.
        map.isRead = true
        map.movePart(one, of: second, to: .onto(first))
        #expect(texts(second) == ["One"])
    }

    @Test func theFingerSaysWhereAPartGoes() throws {
        let (first, second) = two()
        map.add([words("One"), words("Two"), words("Three")], to: first)
        let box = try #require(map.map[first]), rect = try #require(map.plan.rects[first]), drawing = try #require(map.artist.boxes[first])
        let ground = MapPartHands.Ground(id: first, rect: rect, drawing: drawing, scale: 1, isOnRight: false), part = box.parts[0].id
        func drop(_ point: CGPoint) -> MapPartDrop { MapPartHands.drop(of: part, at: point, corner: point, box: box, ground: ground, plan: map.plan) }
        #expect(drop(CGPoint(x: rect.minX - 4, y: rect.minY + 4)) == .place(0))
        #expect(drop(CGPoint(x: rect.minX - 4, y: rect.maxY + 10)) == .place(2))
        let other = try #require(map.plan.rects[second])
        #expect(drop(CGPoint(x: other.midX, y: other.midY)) == .onto(second))
        let out = CGPoint(x: rect.midX, y: rect.maxY + 300)
        #expect(drop(out) == .out(out))
    }

    // MARK: Its letters

    @Test func lettersBelongToABoxOrToTheWholeMap() throws {
        let (first, second) = two()
        map.add([words("Bias")], to: first)
        map.add([words("Bias")], to: second)
        func height(_ id: UUID) -> CGFloat { map.artist.boxes[id]?.size.size.height ?? 0 }
        map.chosen = [first]
        map.scaleLetters(isUp: true)
        map.scaleLetters(isUp: true)
        let other = try #require(map.map[second])
        #expect(map.letters.scale > 1.4 && map.map.letters(of: other).scale == 1)
        map.useLettersForAll()
        #expect(map.map.letters(of: other).scale > 1.4)
        // What comes later looks the same.
        map.add([words("Return")], to: second)
        #expect(map.map[second]?.parts.allSatisfy { $0.scale == map.map[second]?.parts.first?.scale } == true)
        map.chosen = [second]
        map.scaleLetters(isUp: false)
        map.followLetters()
        #expect(map.map[second]?.letters == nil)
    }

    // MARK: Lining up

    @Test func aBoxGoesToTheEdgeOfItsNeighbour() {
        let other = CGRect(x: 100, y: 100, width: 200, height: 80)
        let near = MapGuides(for: CGRect(x: 104, y: 300, width: 140, height: 60), among: [other], near: 6)
        #expect(near.shift == CGSize(width: -4, height: 0) && near.lines == [[CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 360)]])
        #expect(MapGuides(for: CGRect(x: 112, y: 300, width: 140, height: 60), among: [other], near: 6) == MapGuides(for: .zero, among: [], near: 6))
        // The middle counts too, and the closest line wins.
        let middle = MapGuides(for: CGRect(x: 400, y: 122, width: 100, height: 40), among: [other], near: 6)
        #expect(middle.shift == CGSize(width: 0, height: -2))
        #expect(MapGuides(for: CGRect(x: 104, y: 3000, width: 140, height: 60), among: [other], near: 6).lines.isEmpty, "too far away")
    }

    // MARK: Side pages

    @Test func sidePagesHaveKindsOfTheirOwn() throws {
        let defaults = try #require(UserDefaults(suiteName: "BoxTests.\(UUID().uuidString)"))
        #expect(SidePageKind.offered(in: defaults).count == 4)
        // The ones from before had no kind.
        #expect(SidePageKind.of(nil, in: defaults).id == SidePageKind.derivation)
        var all = SidePageKind.all(in: defaults)
        all.append(SidePageKind(id: "proof", name: "Proof", colour: FolderTint.teal.rawValue, pattern: .empty))
        all[0].isOff = true
        SidePageKind.save(all, in: defaults)
        #expect(SidePageKind.offered(in: defaults).map(\.id).contains("proof") && SidePageKind.offered(in: defaults).count == 4)
        SidePageKind.used("proof", in: defaults)
        #expect(SidePageKind.next(in: defaults).id == "proof")
    }

    // MARK: Equations

    /// Some pictures of equations came out as empty paper.
    @Test func anEmptyPictureOfAnEquationIsNoticed() {
        func pdf(_ draw: (CGContext) -> Void) -> Data {
            UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 180, height: 40)).pdfData {
                $0.beginPage()
                draw($0.cgContext)
            }
        }
        let empty = pdf { _ in }, full = pdf {
            $0.setFillColor(UIColor.black.cgColor)
            $0.fill(CGRect(x: 20, y: 18, width: 60, height: 2))
        }
        #expect(!FormulaPicture.isDrawn(empty) && FormulaPicture.isDrawn(full))
        #expect(!FormulaPicture.isChecked(full) && FormulaPicture.isChecked(full + FormulaPicture.mark))
        // The mark behind its end changes nothing.
        #expect(FormulaPicture.isDrawn(full + FormulaPicture.mark))
    }
}
