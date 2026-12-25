//
//  DateChangeTests.swift
//  AppSharedTests
//

import Testing
@testable import AppShared

/// The engine reads "3", "3-7" and a "!" for a new rhythm.
struct DateChangeTests {
    @Test func theEnginesWords() {
        #expect(DateChange(days: 0).text == "0")
        #expect(DateChange(days: 7, spread: 1).text == "7")
        #expect(DateChange(days: 7, spread: 3).text == "7-9")
        #expect(DateChange(days: 7, startsNewRhythm: true).text == "7!")
        #expect(DateChange(days: 0, spread: 2, startsNewRhythm: true).text == "0-1!")
    }
}
