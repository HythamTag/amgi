//
//  StudyGoal.swift
//  DecksFeature
//

import AppCore
package import Foundation

/// A number of new cards to start until a day, whatever else is in the deck.
package struct StudyGoal: Codable, Equatable, Sendable {
    package var cards: Int
    /// The last day; it counts.
    package var day: Date
    /// When the goal was set.
    var start: Date
    /// Cards of the deck that were started before that.
    var started: Int

    package init(cards: Int, day: Date, start: Date, started: Int) {
        self.cards = cards
        self.day = day
        self.start = start
        self.started = started
    }
}

extension StudyGoal {
    /// How far a goal is, and what it takes to reach it.
    struct Way: Equatable, Sendable {
        let done: Int
        /// Still to start. Never more than there are new cards.
        let left: Int
        let newPerDay: Int
        /// The day of the last new card, counted from today.
        let lastNewDay: Int
        /// The day has passed, and there is still something left.
        let isLate: Bool

        var isReached: Bool { left == 0 }
    }

    /// - Parameters:
    ///   - waiting: new cards of the deck that were never shown.
    ///   - started: all others.
    ///   - free: days without cards, counted from today.
    func way(waiting: Int, started: Int, free: Set<Int> = [], now: Date = .now, calendar: Calendar = .current) -> Way {
        let done = min(cards, max(0, started - self.started))
        let left = min(cards - done, max(0, waiting))
        let days = calendar.days(from: now, to: day) + 1
        let perDay: Int
        if left == 0 {
            perDay = 0
        } else if days > 0 {
            perDay = TimingForecast.perDayNeeded(left, until: days, free: free)
        } else {
            // Too late to divide them: it goes on as fast as it was planned.
            perDay = TimingForecast.perDayNeeded(cards, until: max(1, calendar.days(from: start, to: day) + 1), free: [])
        }
        return Way(
            done: done, left: left, newPerDay: perDay,
            lastNewDay: TimingForecast.lastNewDay(waiting: left, perDay: perDay, free: free) ?? 0, isLate: days <= 0 && left > 0
        )
    }
}

/// A goal in words that fit on a folder.
package struct GoalOutlook: Equatable, Sendable {
    package let cards: Int
    package let done: Int
    package let day: Date
    package let newPerDay: Int
    package let isReached: Bool
    package let isLate: Bool
}
