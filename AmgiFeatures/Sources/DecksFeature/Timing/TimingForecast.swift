//
//  TimingForecast.swift
//  DecksFeature
//

import AppCore
import Foundation

/// What a plan means in days and cards, worked out without the engine.
enum TimingForecast {
    struct Visit: Equatable, Sendable {
        let day: Int
        /// `nil` is the first time.
        let after: TimeStep?
    }

    /// The days on which one card comes, when every answer is right.
    static func visits(_ times: [TimeStep]) -> [Visit] {
        var minutes: Float = 0
        return [Visit(day: 0, after: nil)] + times.map { time in
            minutes += time.minutes
            return Visit(day: Int(minutes) / TimeStep.Unit.days.rawValue, after: time)
        }
    }

    /// Cards on each of the next days, when every answer is right.
    /// - Parameters:
    ///   - waiting: new cards that were never shown.
    ///   - due: cards by the day they are due; days before today count for today.
    static func cardsPerDay(_ plan: TimingPlan, waiting: Int, due: [Int: Int], days: Int = 28) -> [Int] {
        guard days > 0 else { return [] }
        let gaps = Set(visits(plan.times).map(\.day)).subtracting([0]).sorted()
        var repeats = Array(repeating: 0, count: days)
        for (day, cards) in due where day < days { repeats[max(0, day)] += cards }
        var waiting = waiting
        var late = 0
        return (0..<days).map { day in
            let new = min(max(0, plan.newPerDay), waiting)
            waiting -= new
            for gap in gaps where day + gap < days { repeats[day + gap] += new }
            let ready = repeats[day] + late
            let shown = min(ready, max(0, plan.repeatsPerDay))
            late = ready - shown
            return new + shown
        }
    }

    struct Way: Equatable, Sendable {
        /// 0 is the day of the exam.
        let daysLeft: Int
        let newPerDay: Int
        /// The day of the last new card, counted from today.
        let lastNewDay: Int
        /// Fewer days are left than should stay without new cards.
        let isLate: Bool
    }

    /// How many new cards a day it takes to have seen all of them in time.
    /// `nil` when the exam is over.
    static func way(to exam: Date, quietDays: Int, waiting: Int, now: Date = .now, calendar: Calendar = .current) -> Way? {
        let left = calendar.days(from: now, to: exam)
        guard left >= 0 else { return nil }
        // Today counts, the exam day does not.
        let room = left - quietDays
        let days = max(1, room > 0 ? room : left)
        let perDay = (waiting + days - 1) / days
        let needed = perDay == 0 ? 0 : (waiting + perDay - 1) / perDay
        return Way(daysLeft: left, newPerDay: perDay, lastNewDay: max(0, needed - 1), isLate: room <= 0 && waiting > 0)
    }
}
