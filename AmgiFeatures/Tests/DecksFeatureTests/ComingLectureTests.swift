//
//  ComingLectureTests.swift
//  DecksFeatureTests
//

import AppCore
import Foundation
import Testing
@testable import DecksFeature

@MainActor
@Suite("Lectures to come")
struct ComingLectureTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> StudyDay {
        try JSONDecoder().decode([StudyDay].self, from: Data("[\"\(year)-\(month)-\(day)\"]".utf8))[0]
    }

    private func noon(_ day: StudyDay) -> Date { day.date(in: calendar) }

    // MARK: Days

    @Test func theyComeAsOftenAsSaid() throws {
        let today = try day(2026, 12, 24), first = try day(2027, 1, 12)
        var lectures = ComingLectures(left: 3, weeks: 2, next: first, cards: 150)
        #expect(lectures.days(from: today, until: 71) == [19, 33, 47])
        // A lecture that is late can come any day.
        #expect(lectures.days(from: first.adding(3), until: 52) == [1, 15, 29])
        // More of them than fit: they come more often.
        lectures.left = 6
        #expect(lectures.days(from: today, until: 71) == [19, 28, 37, 46, 55, 64])
        // Nobody knows when: evenly.
        lectures = ComingLectures(left: 3, weeks: nil, next: first)
        #expect(lectures.days(from: today, until: 67) == [20, 40, 60])
        lectures.left = 0
        #expect(lectures.days(from: today, until: 67).isEmpty)
        // The exam is close: tomorrow, not in the past.
        #expect(ComingLectures(left: 2, weeks: 1, next: first).days(from: today, until: 3) == [1, 1])
    }

    // MARK: New cards

    @Test func aPlanKeepsRoom() throws {
        let today = try day(2027, 1, 1), exam = today.adding(47)
        let lectures = ComingLectures(left: 2, weeks: 2, next: today.adding(10), cards: 100)
        // 40 days to learn 400 cards, instead of 200.
        let without = try #require(TimingForecast.way(to: noon(exam), quietDays: 7, waiting: 200, now: noon(today), calendar: calendar))
        #expect(without.newPerDay == 5 && without.mostPerDay == 5 && without.lastNewDay == 39)
        let way = try #require(TimingForecast.way(
            to: noon(exam), quietDays: 7, waiting: 200, lectures: lectures, now: noon(today), calendar: calendar
        ))
        #expect(way.newPerDay == 10 && way.mostPerDay == 10 && way.lastNewDay == 39 && !way.isLate)
        let coming = way.lectures.coming.map(\.day)
        #expect(coming == [10, 24])
        // Nothing is learned before it is here, and nothing is left over.
        let new = TimingForecast.newCards(perDay: way.newPerDay, waiting: 200, lectures: way.lectures, days: 47)
        let sums = [new.reduce(0) { $0 + $1.known }, new.reduce(0) { $0 + $1.kept }]
        #expect(sums == [200, 200])
        let early = new.prefix(10).reduce(0) { $0 + $1.kept }
        #expect(early == 0)
    }

    @Test func theLastLectureCanNeedMoreThanTheAverage() throws {
        let today = try day(2027, 1, 1), exam = today.adding(47)
        // It comes on day 30, and 10 days are left for its 200 cards.
        let lectures = ComingLectures(left: 1, weeks: 1, next: today.adding(30), cards: 200)
        let way = try #require(TimingForecast.way(
            to: noon(exam), quietDays: 7, waiting: 40, lectures: lectures, now: noon(today), calendar: calendar
        ))
        #expect(way.newPerDay == 20)
        #expect(way.lastNewDay == 39)
    }

    @Test func waitingMeansLessNowAndMoreLater() throws {
        let today = try day(2027, 1, 1), exam = today.adding(47)
        let lectures = ComingLectures(left: 1, weeks: 1, next: today.adding(20), cards: 200, waits: true)
        let way = try #require(TimingForecast.way(
            to: noon(exam), quietDays: 7, waiting: 200, lectures: lectures, now: noon(today), calendar: calendar
        ))
        // 5 a day, and from the 20th day 100 + 200 cards in 20 days.
        #expect(way.newPerDay == 5 && way.mostPerDay == 15 && way.lastNewDay == 39)
        let new = TimingForecast.newCards(perDay: 5, waiting: 200, lectures: way.lectures, days: 47).map(\.all)
        #expect(new[19] == 5 && new[20] == 15)
        let sum = new.reduce(0, +)
        #expect(sum == 400)
    }

    @Test func theChartHoldsTheCardsOfLectures() {
        var plan = TimingPlan()
        plan.newPerDay = 10
        let lectures = TimingForecast.Lectures(coming: [NewLecture(day: 5, cards: 20)])
        let with = TimingForecast.cardsPerDay(plan, waiting: 0, due: [:], days: 20, lectures: lectures)
        #expect(Array(with.prefix(7)) == [0, 0, 0, 0, 0, 10, 20])
        let without = TimingForecast.cardsPerDay(plan, waiting: 0, due: [:], days: 20)
        let sum = without.reduce(0, +)
        #expect(sum == 0)
    }

    // MARK: A lecture is here

    @Test func itsRoomStaysUntilItsCardsAreMade() throws {
        let today = try day(2027, 1, 14), planned = try day(2027, 1, 12)
        var lectures = ComingLectures(left: 3, weeks: 2, next: planned, cards: 150)
        lectures.arrive("/08.pdf", getsCards: true, total: 1000, today: today)
        #expect(lectures.left == 2)
        #expect(lectures.next == (try day(2027, 1, 26)))
        #expect(lectures.known == ["/08.pdf"])
        #expect(lectures.openRoom(on: today, total: 1000) == 150)
        #expect(lectures.openRoom(on: today, total: 1100) == 50)
        #expect(lectures.openRoom(on: today, total: 1172) == 0)
        #expect(lectures.openRoom(on: today, total: 900) == 150)
        // Two weeks later nobody waits for more.
        #expect(lectures.openRoom(on: today.adding(13), total: 1100) == 50)
        #expect(lectures.openRoom(on: today.adding(14), total: 1100) == 0)
        let days = lectures.arrivals(from: today, until: 50, total: 1100)
        #expect(days == [NewLecture(day: 1, cards: 50), NewLecture(day: 12, cards: 150), NewLecture(day: 26, cards: 150)])

        // The next one comes before all cards of this one are made.
        lectures.arrive("/09.pdf", getsCards: true, total: 1100, today: today.adding(2))
        #expect(lectures.openRoom(on: today.adding(2), total: 1100) == 200)
        // Far too early: the ones after it move as well.
        #expect(lectures.next == today.adding(16))
        // One that is only read needs none.
        lectures.arrive("/10.pdf", getsCards: false, total: 1300, today: today.adding(3))
        #expect(lectures.left == 0 && lectures.room == nil)
        lectures.arrive("/11.pdf", getsCards: false, total: 1300, today: today.adding(3))
        #expect(lectures.left == 0)
    }

    @Test func theFileKeepsItAndOldFilesDoNotBreakIt() throws {
        var lectures = ComingLectures(left: 3, weeks: nil, next: try day(2027, 1, 12), cards: 80, waits: true, known: ["/a.pdf", "/b.pdf"])
        lectures.arrive("/c.pdf", getsCards: true, total: 10, today: try day(2027, 1, 12))
        lectures.rename("/a.pdf", to: "/z.pdf")
        lectures.rename("/none.pdf", to: "/x.pdf")
        #expect(lectures.known == ["/b.pdf", "/c.pdf", "/z.pdf"])
        let read = try JSONDecoder().decode(ComingLectures.self, from: try JSONEncoder().encode(lectures))
        #expect(read == lectures)
        let odd = try JSONDecoder().decode(ComingLectures.self, from: Data("{\"left\":\"many\",\"cards\":5}".utf8))
        #expect(odd.left == 0 && odd.cards == 5 && odd.weeks == nil)
        let wrong = try JSONDecoder().decode([ComingLectures].self, from: Data("[7]".utf8))
        #expect(wrong.count == 1 && wrong[0].left == 0)
    }
}
