//
//  CardEditorTests.swift
//  BrowseFeatureTests
//

import AnkiKit
import Foundation
import Testing
@testable import BrowseFeature

@Suite("Card editor")
struct CardEditorTests {
    private func write(_ title: String, into text: String, choose chosen: String = "") throws -> String {
        let key = try #require(FormulaKey.all.first { $0.title == title })
        let range = chosen.isEmpty ? text.endIndex..<text.endIndex : try #require(text.range(of: chosen))
        let result = key.write(into: text, at: range)
        var marked = result.text
        marked.insert("|", at: marked.index(marked.startIndex, offsetBy: result.cursor))
        return marked
    }

    @Test func aKeyPutsTheCursorWhereOneWrites() throws {
        #expect(try write("a/b", into: "") == "\\frac{|}{}")
        #expect(try write("√", into: "x=") == "x=\\sqrt{|}")
        #expect(try write("π", into: "2") == "2\\pi |")
    }

    @Test func aKeyTakesTheChosenText() throws {
        #expect(try write("a/b", into: "x+y=1", choose: "x+y") == "\\frac{x+y}{|}=1")
        #expect(try write("x̂", into: "x+y", choose: "y") == "x+\\hat{y}|")
        #expect(try write("θ", into: "a+1", choose: "a") == "\\theta|+1")
    }

    @Test func theKeysAreAllDifferent() {
        #expect(Set(FormulaKey.all.map(\.title)).count == FormulaKey.all.count)
        #expect(Set(FormulaKey.all.map(\.name)).count == FormulaKey.all.count)
    }

    @Test func prettySignsOfTheKeyboardBecomePlain() {
        #expect(FormulaKey.plain("f’(x) “a” – b") == "f'(x) \"a\" - b")
    }

    @Test func oldVersionsAreKeptInOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let history = NoteHistory(folder: { folder })
        let note = NoteID(1)
        for number in 0..<40 {
            try history.add(["\(number)"], of: note, date: Date(timeIntervalSince1970: Double(number)))
        }
        try history.add(["39"], of: note)
        let versions = history.versions(of: note)
        #expect(versions.count == NoteHistory.limit)
        #expect(versions.first?.fields == ["0"], "the first version stays")
        #expect(versions.last?.fields == ["39"], "the same text is not kept twice")
        #expect(history.versions(of: NoteID(2)).isEmpty)
    }

    @Test func pictureKinds() {
        #expect(CardPicture.fileExtension(of: Data([0x89, 0x50, 0x4E, 0x47, 0, 0])) == "png")
        #expect(CardPicture.fileExtension(of: Data([0xFF, 0xD8, 0xFF, 0xE0])) == "jpg")
        #expect(CardPicture.fileExtension(of: Data("RIFF1234WEBPVP8 ".utf8)) == "webp")
        #expect(CardPicture.fileExtension(of: Data("1234ftypheic".utf8)) == nil, "not shown by every Anki")
        #expect(CardPicture.fileExtension(of: Data()) == nil)
    }

    @Test func tagsAreFoundByTheirWords() {
        let known = ["Robotics::Kinematics", "Robotics::Motion_Planning", "RL::Policy_Gradient"]
        #expect(TagsSection.matches(for: "motion plan", in: known, without: []) == ["Robotics::Motion_Planning"])
        #expect(TagsSection.matches(for: "robotics", in: known, without: [known[0]]) == [known[1]])
        #expect(TagsSection.matches(for: " ", in: known, without: []).isEmpty)
        #expect(TagsSection.title(of: known[1]) == "Robotics › Motion Planning")
    }

    /// A pen is at hand on an iPad, so its paper comes first.
    @Test func aNewFormulaOpensTheWayItWasUsedLast() {
        typealias Way = FormulaWriting.Way
        #expect(Way.first(for: "", last: nil, isPad: true) == .hand)
        #expect(Way.first(for: "", last: nil, isPad: false) == .keys)
        #expect(Way.first(for: " ", last: "keys", isPad: true) == .keys)
        #expect(Way.first(for: "", last: "hand", isPad: false) == .hand)
        // There is something to correct, and with the writing behind it that is
        // easiest on the paper.
        #expect(Way.first(for: "x^2", last: "hand", isPad: true) == .keys)
        #expect(Way.first(for: "x^2", hasInk: true, last: "keys", isPad: true) == .hand)
    }
}
