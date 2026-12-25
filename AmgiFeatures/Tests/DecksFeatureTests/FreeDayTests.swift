//
//  FreeDayTests.swift
//  DecksFeatureTests
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
import Foundation
import Synchronization
import Testing
@testable import DecksFeature

@MainActor
@Suite("Free days")
struct FreeDayTests {
    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> StudyDay {
        try JSONDecoder().decode([StudyDay].self, from: Data("[\"\(year)-\(month)-\(day)\"]".utf8))[0]
    }

    // MARK: Days

    @Test func theNightBelongsToTheDayBefore() throws {
        var berlin = Calendar(identifier: .gregorian)
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        let night = try #require(berlin.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 1)))
        #expect(StudyDay.today(night, calendar: berlin) == (try day(2026, 12, 31)))
        #expect(StudyDay(night, calendar: berlin) == (try day(2027, 1, 1)))
        #expect(StudyDay.today(night.addingTimeInterval(3 * 3600), calendar: berlin) == (try day(2027, 1, 1)))
    }

    @Test func daysCountOverMonthsAndClockChanges() throws {
        let eve = try day(2026, 12, 24)
        #expect(eve.adding(8) == (try day(2027, 1, 1)))
        #expect(eve.adding(-24) == (try day(2026, 11, 30)))
        #expect(eve.days(to: try day(2027, 3, 29)) == 95)
        #expect(eve.days(to: try day(2026, 12, 20)) == -4)
        #expect(eve.weekday() == 3)
        #expect(try day(2027, 1, 3).weekday() == 6)
        #expect(eve < (try day(2027, 1, 1)))
        #expect(String(decoding: try JSONEncoder().encode([try day(2027, 1, 3)]), as: UTF8.self) == "[\"2027-01-03\"]")
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([StudyDay].self, from: Data("[\"2027-13-01\"]".utf8)) }
    }

    @Test func freeDaysThatFollowEachOtherAreOneHoliday() throws {
        let eve = try day(2026, 12, 24)
        let days = StudyDays(free: [eve, eve.adding(1), eve.adding(2), eve.adding(8)])
        #expect(days.holidays == [eve...eve.adding(2), eve.adding(8)...eve.adding(8)])
        #expect(days.freeOffsets(from: eve.adding(1)) == [0, 1, 7])
        #expect(try JSONDecoder().decode(StudyDays.self, from: try JSONEncoder().encode(days)) == days)
        #expect(try JSONDecoder().decode(StudyDays.self, from: Data("{\"week\":[0,1]}".utf8)) == StudyDays())
    }

    // MARK: Cards

    @Test func cardsGoToTheDaysAround() {
        #expect(FreeDays.targets(for: 5, free: [5]) == [4, 6, 3, 7, 2, 8])
        #expect(FreeDays.targets(for: 5, free: [4, 5, 6]) == [3, 7, 2, 8, 1, 9])
        // Never today.
        #expect(FreeDays.targets(for: 1, free: [1]) == [2, 3, 4])
        #expect(FreeDays.targets(for: 2, free: [2]) == [1, 3, 4, 5])
        // Never on the exam or after it.
        #expect(FreeDays.targets(for: 5, free: [5], exams: [7]) == [4, 6, 3, 2])
        #expect(FreeDays.targets(for: 5, free: [5], exams: [2, 6]) == [4, 3, 2])
        #expect(FreeDays.targets(for: 1, free: [1], exams: [2]).isEmpty)
    }

    @Test func aFreeDayHasNoCardsAndNoneIsLost() {
        var plan = TimingPlan()
        plan.newPerDay = 10
        let due = [0: 5, 1: 20, 2: 30, 3: 40]
        let all = TimingForecast.cardsPerDay(plan, waiting: 0, due: due, days: 30)
        let free = TimingForecast.cardsPerDay(plan, waiting: 0, due: due, days: 30, free: [2])
        #expect(Array(all.prefix(5)) == [5, 20, 30, 40, 0])
        #expect(Array(free.prefix(6)) == [5, 28, 0, 48, 7, 7])
        let sums: [Int] = [all, free].map { $0.reduce(0, +) }
        #expect(sums == [95, 95])
        // New cards wait one day longer.
        let new = TimingForecast.cardsPerDay(plan, waiting: 30, due: [:], days: 60, free: [1])
        #expect(new[0] == 10)
        #expect(new[1] == 0)
        #expect(new[2] >= 10)
        #expect(TimingForecast.lastNewDay(waiting: 30, perDay: 10, free: [1]) == 3)
        #expect(TimingForecast.lastNewDay(waiting: 30, perDay: 10) == 2)
        #expect(TimingForecast.lastNewDay(waiting: 0, perDay: 10) == nil)
        #expect(TimingForecast.lastNewDay(waiting: 5, perDay: 0) == nil)
    }

    @Test func theWayToAnExamLeavesFreeDaysOut() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9)))
        let exam = now.addingTimeInterval(17 * 86400)
        let without = try #require(TimingForecast.way(to: exam, quietDays: 7, waiting: 100, now: now, calendar: calendar))
        #expect(without.newPerDay == 10 && without.lastNewDay == 9 && !without.isLate)
        let way = try #require(TimingForecast.way(to: exam, quietDays: 7, waiting: 100, free: [0, 1, 2, 3, 4], now: now, calendar: calendar))
        #expect(way.newPerDay == 20 && way.lastNewDay == 9 && !way.isLate)
        let late = try #require(TimingForecast.way(to: exam, quietDays: 7, waiting: 70, free: Set(0..<10), now: now, calendar: calendar))
        #expect(late.newPerDay == 10 && late.lastNewDay == 16 && late.isLate)
    }

    @Test func theCardsOfAFreeDayMoveOnce() async throws {
        let today = try day(2026, 12, 28)
        let changes = Mutex<[Int: String]>([:])
        await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.cardClient.search = { query in
                guard query.contains("prop:due=4 "), query.contains("-is:learn"), changes.withLock(\.isEmpty) else { return [] }
                return query.contains("prop:ivl<7") ? [CardID(1), CardID(2)] : (1...6).map { CardID(rawValue: $0) }
            }
            $0.cardClient.change = { change, cards in
                guard case .setDueDate(let day) = change else { return }
                changes.withLock { all in
                    for card in cards { all[Int(card.rawValue)] = day }
                }
            }
        } operation: {
            let cards = FreeDayCards()
            await cards.move(StudyDays(free: [today.adding(4)]), exams: [today.adding(40)], today: today)
        }
        // The two that come often go to the nearest day.
        #expect(changes.withLock(\.self) == [1: "3", 2: "3", 3: "3", 4: "5", 5: "2", 6: "6"])
    }
}
