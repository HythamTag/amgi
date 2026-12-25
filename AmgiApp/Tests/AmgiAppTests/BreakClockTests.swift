//
//  BreakClockTests.swift
//  AmgiAppTests
//

import Foundation
import ReviewCore
import Testing

@Suite("Breaks")
struct BreakClockTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func clock(minutes: [Double]) -> BreakClock {
        var clock = BreakClock(now: start)
        for minute in minutes { clock.answered(at: start.addingTimeInterval(minute * 60)) }
        return clock
    }

    @Test func aBreakIsOfferedAfterTheTime() {
        let early = clock(minutes: [1, 10, 24.9])
        #expect(!early.isDue(after: 25) && early.cards == 3)
        let late = clock(minutes: [1, 10, 20, 25])
        #expect(late.isDue(after: 25) && late.minutes == 25 && late.cards == 4)
        #expect(!late.isDue(after: 45))
        #expect(!late.isDue(after: 0))
    }

    /// Someone who went away for a while had a break. Someone who wrote on
    /// one card for ten minutes had none.
    @Test func aPauseIsABreak() {
        let away = clock(minutes: [1, 10, 26, 30])
        #expect(away.minutes == 4 && away.cards == 2)
        let long = clock(minutes: [2, 14, 25])
        #expect(long.isDue(after: 25))
    }

    /// The clock of the iPad can be set back.
    @Test func aClockThatWasSetBackStartsAgain() {
        let back = clock(minutes: [20, 5, 10])
        #expect(back.minutes == 5 && back.cards == 2)
    }
}
