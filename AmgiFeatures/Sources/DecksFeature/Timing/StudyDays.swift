//
//  StudyDays.swift
//  DecksFeature
//

package import AppCore

/// How much someone learns on a day of the week. The engine knows three kinds.
package enum DayLoad: Int, Codable, CaseIterable, Sendable {
    case full, half, little
}

/// The days on which someone does not learn at all, and what fits into a week.
/// The same for every deck.
package struct StudyDays: Codable, Equatable, Sendable {
    package var free: Set<StudyDay>
    /// Monday first.
    package var week: [DayLoad]

    package static let fullWeek = Array(repeating: DayLoad.full, count: 7)

    package init(free: Set<StudyDay> = [], week: [DayLoad] = StudyDays.fullWeek) {
        self.free = free
        self.week = week.count == 7 ? week : Self.fullWeek
    }

    private enum CodingKeys: CodingKey { case free, week }

    package init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            free: Set((try? values.decodeIfPresent([StudyDay].self, forKey: .free)) ?? []),
            week: (try? values.decodeIfPresent([DayLoad].self, forKey: .week)) ?? Self.fullWeek
        )
    }

    /// In order, so that the file is the same when nothing has changed.
    package func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(free.sorted(), forKey: .free)
        try values.encode(week, forKey: .week)
    }

    package func load(on day: StudyDay) -> DayLoad { week[day.weekday()] }

    /// The free days, counted from today.
    package func freeOffsets(from today: StudyDay = .today()) -> Set<Int> {
        Set(free.map { today.days(to: $0) }.filter { $0 >= 0 })
    }

    /// Free days that follow each other are one holiday.
    package var holidays: [ClosedRange<StudyDay>] {
        free.sorted().reduce(into: []) { result, day in
            if let last = result.last, last.upperBound.adding(1) == day {
                result[result.count - 1] = last.lowerBound...day
            } else {
                result.append(day...day)
            }
        }
    }
}

/// Where the cards of a free day go. Days are counted from today.
enum FreeDays {
    /// At most so many days before a free day, and as many after it.
    private static let reach = 3
    private static let search = 60

    /// The nearest days on which someone learns, in turn before and after.
    ///
    /// Never today, which has its cards already, and never the day of an exam
    /// or later: a card must be seen before.
    static func targets(for day: Int, free: Set<Int>, exams: [Int] = []) -> [Int] {
        let exam = exams.filter { $0 > day }.min() ?? .max
        let before = (max(1, day - search)..<max(1, day)).reversed().filter { !free.contains($0) }.prefix(reach)
        let after = (day + 1...day + search).filter { !free.contains($0) && $0 < exam }.prefix(reach)
        return (0..<reach).flatMap { index in
            [before, after].compactMap { $0.dropFirst(index).first }
        }
    }
}
