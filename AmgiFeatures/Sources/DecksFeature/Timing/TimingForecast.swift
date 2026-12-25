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
    ///   - free: days without cards; theirs go to the days around them.
    static func cardsPerDay(
        _ plan: TimingPlan, waiting: Int, due: [Int: Int], days: Int = 28, free: Set<Int> = [], exams: [Int] = []
    ) -> [Int] {
        guard days > 0 else { return [] }
        let gaps = Set(visits(plan.times).map(\.day)).subtracting([0]).sorted()
        let places = Dictionary(uniqueKeysWithValues: free.map { ($0, FreeDays.targets(for: $0, free: free, exams: exams)) })
        var repeats = Array(repeating: 0, count: days)
        for (day, cards) in due where day < days {
            guard day > 0, let places = places[day], !places.isEmpty else {
                repeats[max(0, day)] += cards
                continue
            }
            for (index, place) in places.enumerated() where place < days {
                repeats[place] += cards / places.count + (index < cards % places.count ? 1 : 0)
            }
        }
        var waiting = waiting
        var late = 0
        return (0..<days).map { day in
            let isFree = free.contains(day)
            let new = isFree ? 0 : min(max(0, plan.newPerDay), waiting)
            waiting -= new
            for gap in gaps {
                // The day before a free one can be today, which has passed.
                let place = places[day + gap]?.first { $0 > day } ?? day + gap
                if place < days { repeats[place] += new }
            }
            let ready = repeats[day] + late
            let shown = isFree ? 0 : min(ready, max(0, plan.repeatsPerDay))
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
    /// - Parameter free: days without cards, counted from today.
    static func way(
        to exam: Date, quietDays: Int, waiting: Int, free: Set<Int> = [], now: Date = .now, calendar: Calendar = .current
    ) -> Way? {
        let left = calendar.days(from: now, to: exam)
        guard left >= 0 else { return nil }
        // Today counts, the exam day does not.
        func learning(_ days: Int) -> Int { days <= 0 ? 0 : (0..<days).count { !free.contains($0) } }
        let room = learning(left - quietDays)
        let days = max(1, room > 0 ? room : learning(left))
        let perDay = (waiting + days - 1) / days
        return Way(
            daysLeft: left, newPerDay: perDay, lastNewDay: lastNewDay(waiting: waiting, perDay: perDay, free: free) ?? 0,
            isLate: room <= 0 && waiting > 0
        )
    }

    /// The day on which the last new card is shown. `nil` when there is none.
    static func lastNewDay(waiting: Int, perDay: Int, free: Set<Int> = []) -> Int? {
        guard waiting > 0, perDay > 0 else { return nil }
        var left = (waiting + perDay - 1) / perDay, day = 0
        while true {
            if !free.contains(day) { left -= 1 }
            if left <= 0 { return day }
            day += 1
        }
    }
}
