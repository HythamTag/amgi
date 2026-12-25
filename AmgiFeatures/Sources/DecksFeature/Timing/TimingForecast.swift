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
    ///   - lectures: new cards that come later.
    static func cardsPerDay(
        _ plan: TimingPlan, waiting: Int, due: [Int: Int], days: Int = 28, free: Set<Int> = [], exams: [Int] = [],
        lectures: Lectures = Lectures()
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
        let newCards = newCards(perDay: plan.newPerDay, waiting: waiting, lectures: lectures, days: days, free: free)
        var late = 0
        return (0..<days).map { day in
            let isFree = free.contains(day), new = newCards[day].all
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

    // MARK: New cards

    /// The lectures that a plan keeps room for.
    struct Lectures: Equatable, Sendable {
        var coming: [NewLecture] = []
        /// The number of new cards a day goes up when a lecture comes, so that
        /// all are seen before this day. `nil` keeps it the same.
        var growsUntil: Int?
    }

    struct NewCards: Equatable, Sendable {
        /// Of those that are here now.
        var known = 0
        /// Of lectures that come later.
        var kept = 0

        var all: Int { known + kept }
    }

    /// The new cards of each of the next days.
    static func newCards(perDay: Int, waiting: Int, lectures: Lectures, days: Int, free: Set<Int> = []) -> [NewCards] {
        var rate = max(0, perDay), known = waiting, kept = 0
        return (0..<max(0, days)).map { day in
            let come = lectures.coming.reduce(0) { $0 + ($1.day == day ? $1.cards : 0) }
            if come > 0 {
                kept += come
                if let end = lectures.growsUntil { rate = max(rate, perDayNeeded(known + kept, from: day, until: end, free: free)) }
            }
            guard !free.contains(day) else { return NewCards() }
            let first = min(rate, known), second = min(rate - first, kept)
            known -= first
            kept -= second
            return NewCards(known: first, kept: second)
        }
    }

    private static func learningDays(from day: Int = 0, until end: Int, free: Set<Int>) -> Int {
        day < end ? (day..<end).count { !free.contains($0) } : 0
    }

    /// So that the last one is seen the day before `end`.
    private static func perDayNeeded(_ cards: Int, from day: Int = 0, until end: Int, free: Set<Int>) -> Int {
        let days = max(1, learningDays(from: day, until: end, free: free))
        return (cards + days - 1) / days
    }

    struct Way: Equatable, Sendable {
        /// 0 is the day of the exam.
        let daysLeft: Int
        let newPerDay: Int
        /// Later, when more lectures are here. Often the same number.
        let mostPerDay: Int
        /// The day of the last new card, counted from today.
        let lastNewDay: Int
        /// Fewer days are left than should stay without new cards.
        let isLate: Bool
        let lectures: Lectures
    }

    /// How many new cards a day it takes to have seen all of them in time.
    /// `nil` when the exam is over.
    /// - Parameters:
    ///   - total: all cards that are here, also those seen already.
    ///   - free: days without cards, counted from today.
    static func way(
        to exam: Date, quietDays: Int, waiting: Int, total: Int = 0, lectures: ComingLectures? = nil,
        free: Set<Int> = [], now: Date = .now, calendar: Calendar = .current
    ) -> Way? {
        let left = calendar.days(from: now, to: exam)
        guard left >= 0 else { return nil }
        // Today counts, the exam day does not.
        let isTight = learningDays(until: left - quietDays, free: free) == 0
        let end = isTight ? left : left - quietDays
        let coming = lectures?.arrivals(from: .today(now, calendar: calendar), until: end, total: total) ?? []
        let known = perDayNeeded(waiting, until: end, free: free)
        // One number for all days. The cards of a lecture can't be learned
        // before it comes, so the last ones can need more than all together.
        let even = coming.indices.reduce(perDayNeeded(waiting + coming.reduce(0) { $0 + $1.cards }, until: end, free: free)) { most, index in
            max(most, perDayNeeded(coming[index...].reduce(0) { $0 + $1.cards }, from: coming[index].day, until: end, free: free))
        }
        let waits = lectures?.waits == true
        let perDay = waits ? known : even
        let plan = Lectures(coming: coming, growsUntil: waits ? end : nil)
        let new = newCards(perDay: perDay, waiting: waiting, lectures: plan, days: left, free: free).map(\.all)
        return Way(
            daysLeft: left, newPerDay: perDay, mostPerDay: max(perDay, new.max() ?? 0),
            lastNewDay: new.lastIndex { $0 > 0 } ?? lastNewDay(waiting: waiting, perDay: perDay, free: free) ?? 0,
            isLate: isTight && waiting > 0, lectures: plan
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
