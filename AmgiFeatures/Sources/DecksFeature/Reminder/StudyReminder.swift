//
//  StudyReminder.swift
//  DecksFeature
//

import AnkiKit
package import AppCore
package import Foundation
import Theme

/// Once a day, when cards are waiting.
package struct StudyReminder: Codable, Equatable, Sendable {
    package static let key = "study.reminder"

    package var isOn = false
    package var hour = 18
    package var minute = 0

    package init() {}

    /// - Parameter data: as in the settings; anything else is the default.
    package init(data: Data) { self = (try? JSONDecoder().decode(Self.self, from: data)) ?? Self() }

    package var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

/// An exam that a reminder can count down to.
package struct ReminderExam: Equatable, Sendable {
    let subject: String
    let day: StudyDay

    package init(subject: String, day: StudyDay) {
        self.subject = subject
        self.day = day
    }
}

/// What one reminder says.
package struct ReminderNote: Equatable, Sendable {
    package let date: Date
    package let title: String
    package let text: String

    /// Two weeks: someone who stays away longer does not want to hear it.
    static let days = 14
    /// An exam further away than this is no reason to hurry.
    private static let near = 60

    /// Those from now on. Silent when no card waits, on free days, and on the
    /// day of an exam.
    ///
    /// - Parameters:
    ///   - left: the cards of today that are still there.
    ///   - due: how many cards come on the days after today.
    ///   - free: days without cards, counted from today.
    static func coming(
        _ reminder: StudyReminder, now: Date, left: DeckCounts, due: [Int: Int], free: Set<Int>, exams: [ReminderExam],
        calendar: Calendar = .current
    ) -> [ReminderNote] {
        let today = StudyDay.today(now, calendar: calendar)
        var cards = left.total
        var notes: [ReminderNote] = []
        for offset in 0..<days {
            // Until the next note is planned, nobody has learned: what is due
            // comes on top.
            if offset > 0 { cards += due[offset, default: 0] }
            let day = today.adding(offset, calendar: calendar)
            guard cards > 0, !free.contains(offset), !exams.contains(where: { $0.day == day }) else { continue }
            let noon = day.date(in: calendar)
            guard let date = calendar.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: noon), date > now else { continue }
            notes.append(ReminderNote(date: date, title: title(cards, isToday: offset == 0), text: text(on: day, exams: exams, calendar: calendar)))
        }
        return notes
    }

    /// New cards of later days are not known, so that number is the least.
    private static func title(_ cards: Int, isToday: Bool) -> String {
        isToday ? L("\(cards) cards are left for today") : L("At least \(cards) cards wait for you")
    }

    private static func text(on day: StudyDay, exams: [ReminderExam], calendar: Calendar) -> String {
        let next = exams.map { (exam: $0, left: day.days(to: $0.day, calendar: calendar)) }
            .filter { (1...near).contains($0.left) }
            .min { $0.left < $1.left }
        return next.map { "\($0.exam.subject): \(L("exam in \($0.left) days"))" } ?? L("One round now keeps tomorrow small.")
    }
}
