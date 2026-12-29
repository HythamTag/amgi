//
//  TextSideTests.swift
//  AmgiAppTests
//

import Foundation
@testable import Handwriting
import Testing
import UIKit
@testable import SubjectsFeature

/// To which side words go, on a page and in a box.
@MainActor
@Suite("The side of words")
struct TextSideTests {
    private func lines(_ side: TextSide?, _ parts: [MapPart] = [], title: String = "Value", room: CGSize? = nil) -> MapBoxDrawing {
        var look = MapBoxLook(title: title, parts: parts, room: room)
        look.letters.side = side
        return MapBoxDrawing(look)
    }

    private func words(_ text: String) -> MapPart { MapPart(.words(TypedText(plain: text)), written: "a.ink") }

    // MARK: On a page

    @Test func theSideIsKept() throws {
        let text = TypedText(plain: "one\nlonger line").with(.right)
        #expect(try JSONDecoder().decode(TypedText.self, from: JSONEncoder().encode(text)) == text)
        // Words of an older version have none.
        let old = Data(#"{"lines":[],"font":"print","size":20}"#.utf8)
        #expect(try JSONDecoder().decode(TypedText.self, from: old).side == .left)
        // Typing goes on at the same side.
        let look = TypedLook(width: 300)
        #expect(TypedText(text.attributed(look), like: text, scale: 1) == text)
    }

    @Test func theSizeIsTheSameOnEverySide() {
        let text = TypedText(plain: "one\nlonger line")
        for side in TextSide.allCases {
            #expect(text.with(side).width == text.width && text.with(side).height(width: 200) == text.height(width: 200))
        }
    }

    /// Their signs would stand anywhere.
    @Test func listsStayAtTheLeft() throws {
        var text = TypedText(plain: "one\ntwo").with(.centre)
        text.lines[1].style = .bullet
        func side(_ place: Int) -> NSTextAlignment? {
            (text.attributed(TypedLook(width: 300)).attribute(.paragraphStyle, at: place, effectiveRange: nil) as? NSParagraphStyle)?.alignment
        }
        #expect(side(0) == .center)
        #expect(side(5) != .center)
    }

    @Test func addedWordsLookLikeTheOldOnes() {
        var old = TypedText(plain: "a").with(.centre)
        (old.size, old.font) = (28, .book)
        let new = TypedText(plain: "a b").looking(like: old)
        #expect(new.plain == "a b" && new.side == .centre && new.size == 28 && new.font == .book)
    }

    // MARK: In a box

    /// Nobody has to choose anything: a name alone is in the middle, and what
    /// is read goes on from the left.
    @Test func aBoxFindsItsSide() throws {
        let alone = lines(nil), ends = try #require(alone.nameEnds)
        #expect(alone.shownSide == .centre)
        #expect(((ends.lowerBound + ends.upperBound) / 2 - alone.rect.midX).magnitude < 1)
        let full = lines(nil, [words("many words in it")])
        #expect(full.shownSide == .left && full.nameEnds?.lowerBound == MapBoxDrawing.side)
        // Someone goes on writing there.
        #expect(lines(nil, room: CGSize(width: 400, height: 200)).shownSide == .left)
    }

    @Test func everythingInItGoesAlong() throws {
        let parts = [words("a"), MapPart(.formula(tex: "x", file: "f.pdf"), size: CGSize(width: 40, height: 20), written: "b.ink")]
        func places(_ side: TextSide) -> [CGRect] { lines(side, parts, title: "A long name for it").oneLiners.map(\.place) }
        let (left, middle, right) = (places(.left), places(.centre), places(.right)), box = lines(.left, parts, title: "A long name for it").rect
        #expect(left.count == 2 && middle.count == 2 && right.count == 2)
        for number in 0..<2 {
            #expect((middle[number].midX - box.midX).magnitude < 1)
            #expect(left[number].minX < middle[number].minX && middle[number].minX < right[number].minX)
            #expect(left[number].size == right[number].size)
        }
    }

    /// A name in the middle has room on both sides.
    @Test func writingInFrontOfANameBelongsToIt() throws {
        let box = lines(.centre, room: CGSize(width: 400, height: 200)), ends = try #require(box.nameEnds)
        let ink = MapBoxInk(size: box.rect.size, bar: box.nameRoom, hasName: true, nameEnds: ends, end: box.end)
        let before = ink.sorted([CGRect(x: ends.lowerBound - 60, y: 8, width: 50, height: 20)])
        #expect(before.name == [0] && before.isBefore)
        let after = ink.sorted([CGRect(x: ends.upperBound + 10, y: 8, width: 50, height: 20)])
        #expect(after.name == [0] && !after.isBefore)
    }

    @Test func onlyTheSideChanges() throws {
        var map = MindMap(title: "Map", center: .zero), text = TypedText(plain: "own")
        text.font = .book
        let id = map.middle.id
        map.change(id) { $0.parts = [MapPart(.words(text))] }
        map.setSide(.centre, of: [id])
        #expect(map.middle.letters?.side == .centre)
        guard case .words(let now)? = map.middle.parts.first?.content else {
            Issue.record("The words are gone")
            return
        }
        #expect(now.font == .book, "Words with a font of their own keep it")
        map.setSide(nil, of: [id])
        #expect(map.middle.letters == nil, "It is like all others again")
    }
}
