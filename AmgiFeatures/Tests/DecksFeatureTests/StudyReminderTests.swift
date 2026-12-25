//
//  StudyReminderTests.swift
//  DecksFeatureTests
//

import AnkiKit
import AppCore
import Foundation
import Testing
@testable import DecksFeature

@Suite("The reminder to study")
struct StudyReminderTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: month == 12 ? 2026 : 2027, month: month, day: day, hour: hour)) ?? .distantPast
    }

    private func notes(
        at now: Date, left: Int, due: [Int: Int] = [:], free: Set<Int> = [], exams: [ReminderExam] = []
    ) -> [ReminderNote] {
        var reminder = StudyReminder()
        reminder.isOn = true
        return ReminderNote.coming(
            reminder, now: now, left: DeckCounts(newCount: 0, learnCount: 0, reviewCount: left), due: due, free: free, exams: exams,
            calendar: calendar
        )
    }

    @Test func itSaysHowManyCardsWait() {
        let notes = notes(at: date(25, 15), left: 38, due: [0: 99, 1: 10])
        #expect(notes.count == ReminderNote.days)
        #expect(notes.first?.date == date(25, 18))
        #expect(notes.first?.title.contains("38") == true)
        #expect(notes.dropFirst().first?.title.contains("48") == true)
    }

    @Test func itIsSilentWithoutCards() {
        #expect(notes(at: date(25, 15), left: 0).isEmpty)
        // The cards come in two days, so the first note does too.
        #expect(notes(at: date(25, 15), left: 0, due: [2: 7]).first?.date == date(27, 18))
        // The time has passed for today.
        #expect(notes(at: date(25, 19), left: 5).first?.date == date(26, 18))
    }

    @Test func itIsSilentOnFreeDaysAndExamDays() {
        #expect(notes(at: date(25, 15), left: 5, free: [0, 1]).first?.date == date(27, 18))
        let exam = ReminderExam(subject: "Robotics III", day: StudyDay(date(2, 17, month: 1), calendar: calendar))
        let notes = notes(at: date(25, 15), left: 5, exams: [exam])
        #expect(notes.count == ReminderNote.days - 1)
        #expect(!notes.contains { $0.date == date(2, 18, month: 1) })
        #expect(notes.first?.text.contains("Robotics III") == true)
        #expect(notes.first?.text.contains("8") == true)
    }

    @Test func theSettingIsKept() {
        var reminder = StudyReminder()
        reminder.isOn = true
        reminder.hour = 7
        #expect(StudyReminder(data: reminder.data) == reminder)
        #expect(StudyReminder(data: Data()) == StudyReminder())
    }
}
