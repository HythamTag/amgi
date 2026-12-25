//
//  FirstTimeTests.swift
//  AppSharedTests
//

import Testing
@testable import AppShared

/// The rule was compared with the engine, card by card.
@Suite("When a new card comes for the first time")
struct FirstTimeTests {
    private typealias Line = FirstTime.Line

    private func day(_ rank: Int, _ lines: [Line], today: Int = 20, perDay: Int = 20) -> Int? {
        FirstTime.day(rank: rank, in: lines, today: today, perDay: perDay)
    }

    @Test func oneDeckGoesInItsOrder() {
        let line = Line(waiting: .max, perDay: 20)
        #expect(day(0, [line]) == 0)
        #expect(day(19, [line]) == 0)
        #expect(day(20, [line]) == 1)
        #expect(day(0, [line], today: 0) == 1)
    }

    @Test func aDeckWaitsForThoseBeforeIt() {
        let last = Line(waiting: .max, perDay: 20)
        #expect(day(0, [Line(waiting: 30, perDay: 20), last]) == 1)
        // The first one takes only five a day, so both come today.
        #expect(day(0, [Line(waiting: 30, perDay: 5), last]) == 0)
        #expect(day(15, [Line(waiting: 30, perDay: 5), last]) == 1)
    }

    @Test func withoutNewCardsThereIsNoDay() {
        #expect(day(0, [Line(waiting: .max, perDay: 0)]) == nil)
        #expect(day(0, [Line(waiting: .max, perDay: 20)], today: 0, perDay: 0) == nil)
        #expect(day(0, []) == nil)
    }
}
