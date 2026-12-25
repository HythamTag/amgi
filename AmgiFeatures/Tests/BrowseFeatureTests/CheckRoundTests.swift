import AnkiKit
import Foundation
import Testing
@testable import BrowseFeature

@Suite struct CheckRoundTests {
    private func ids(_ range: ClosedRange<Int64>) -> [NoteID] { range.map { NoteID($0) } }

    @Test func beginsWithTheFirstOpenCard() {
        let round = CheckRound(ids(1...4), checked: [NoteID(1), NoteID(2)])
        #expect(round.current == NoteID(3))
        #expect(round.checkedCount == 2)
        #expect(CheckRound(ids(1...2), checked: Set(ids(1...2))).current == nil)
        #expect(CheckRound([], checked: []).isFinished == false)
    }

    @Test func goodGoesOnToTheNextOpenCard() {
        var round = CheckRound(ids(1...4), checked: [NoteID(2)])
        round.check()
        #expect(round.current == NoteID(3))
        round.forward()
        round.check()
        #expect(round.current == nil)
        #expect(!round.isFinished)
        round.toOpenOnes()
        #expect(round.current == NoteID(3))
        round.check()
        #expect(round.isFinished)
    }

    @Test func aDeletedCardLeavesAndComesBack() {
        var round = CheckRound(ids(1...3), checked: [])
        round.forward()
        round.drop(NoteID(2))
        #expect(round.current == NoteID(3))
        #expect(round.ids.count == 2)
        round.putBack(NoteID(2), at: 1)
        #expect(round.ids == ids(1...3))
        #expect(round.current == NoteID(2))
        round.forward()
        round.drop(NoteID(1))
        #expect(round.current == NoteID(3))
    }

    @Test func theLastCardCanGo() {
        var round = CheckRound(ids(1...1), checked: [])
        round.drop(NoteID(1))
        #expect(round.current == nil)
        round.putBack(NoteID(1), at: 0)
        #expect(round.current == NoteID(1))
    }

    @Test func againForgetsOnlyThisList() {
        var round = CheckRound(ids(1...2), checked: Set(ids(1...3)))
        round.again()
        #expect(round.checked == [NoteID(3)])
        #expect(round.current == NoteID(1))
        round.back()
        #expect(round.current == NoteID(1))
    }

    @Test func whatIsCheckedIsKept() throws {
        let file = URL.temporaryDirectory.appending(path: "checked-\(UUID().uuidString).json")
        let store = CheckedCards(file: file)
        #expect(store.load().isEmpty)
        try store.save([NoteID(5), NoteID(1)])
        #expect(store.load() == [NoteID(1), NoteID(5)])
        try? FileManager.default.removeItem(at: file)
    }
}
