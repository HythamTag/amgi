//
//  StudyRecord.swift
//  SubjectsFeature
//

import AnkiKit

/// What was done on which day. Days are counted from today: yesterday is -1.
struct StudyRecord: Equatable, Sendable {
    /// Answers on a day. Days without any are not in here.
    let answers: [Int: Int]
    private let milliseconds: [Int: Int]

    init(_ reviews: ReviewCountsAndTimes = .init()) {
        answers = reviews.count.mapValues(Self.total).filter { $0.value > 0 }
        milliseconds = reviews.time.mapValues(Self.total)
    }

    private static func total(_ day: ReviewCountsAndTimes.Reviews) -> Int {
        day.learn + day.relearn + day.young + day.mature + day.filtered
    }

    /// How many days in a row, up to today or yesterday.
    var streak: Int { DayStreak.count(totals: answers, window: 366) }

    func minutes(on day: Int) -> Int {
        guard let time = milliseconds[day], time > 0 else { return 0 }
        return max(1, Int((Double(time) / 60_000).rounded()))
    }

    func answers(in days: ClosedRange<Int>) -> Int { days.reduce(0) { $0 + (answers[$1] ?? 0) } }

    func minutes(in days: ClosedRange<Int>) -> Int {
        Int((Double(days.reduce(0) { $0 + (milliseconds[$1] ?? 0) }) / 60_000).rounded())
    }

    /// The next day with answers before or after this one.
    func neighbour(of day: Int, step: Int) -> Int? {
        let days = answers.keys.filter { step < 0 ? $0 < day : $0 > day }
        return step < 0 ? days.max() : days.min()
    }

    /// How full the square of a day is, in four steps. A usual day is in the
    /// middle, so that one huge day does not make all the others pale.
    func level(on day: Int) -> Int {
        guard let count = answers[day] else { return 0 }
        let sorted = answers.values.sorted()
        let usual = max(sorted[sorted.count / 2], 1)
        return switch Double(count) / Double(usual) {
        case ..<0.5: 1
        case ..<1: 2
        case ..<1.5: 3
        default: 4
        }
    }
}

/// The squares of the study days: a column for each week, the newest last.
struct StudyDayGridDays: Equatable {
    let weeks: Int
    /// Which row today is in, counted from the first day of the week.
    let todayRow: Int

    /// - Parameter weekday: today's, as the calendar counts them; 1 is Sunday.
    init(weeks: Int, weekday: Int, firstWeekday: Int) {
        self.weeks = weeks
        todayRow = (weekday - firstWeekday + 7) % 7
    }

    /// `nil` for the days of this week that are still to come.
    func day(week: Int, row: Int) -> Int? {
        guard (0..<weeks).contains(week), (0..<7).contains(row) else { return nil }
        let day = (week - weeks + 1) * 7 + row - todayRow
        return day > 0 ? nil : day
    }
}

/// A part of a subject, and how well it goes.
struct WeakPart: Identifiable, Equatable, Sendable {
    let deck: DeckInfo
    let name: String
    /// How many of 100 answers were right in the last 30 days.
    let right: Int

    var id: DeckID { deck.id }

    /// Fewer answers say nothing.
    private static let leastAnswers = 10
    /// From here on it goes well enough.
    private static let good = 90
    static let shown = 4

    /// `nil` when there are too few answers, or when it goes well.
    init?(deck: DeckInfo, name: String, buttons: ButtonsBuckets.ButtonCounts) {
        let all = buttons.answers, missed = buttons.missed
        guard all >= Self.leastAnswers else { return nil }
        let right = (all - missed) * 100 / all
        guard right < Self.good else { return nil }
        self.deck = deck
        self.name = name
        self.right = right
    }

    /// The worst first.
    static func worst(_ parts: [WeakPart]) -> [WeakPart] {
        Array(parts.sorted { ($0.right, $0.name) < ($1.right, $1.name) }.prefix(shown))
    }
}

extension ButtonsBuckets.ButtonCounts {
    var answers: Int { (learning + young + mature).reduce(0, +) }
    /// The first button of each is “Again”.
    var missed: Int { [learning, young, mature].reduce(0) { $0 + ($1.first ?? 0) } }
}
