//
//  StudyDay.swift
//  AppCore
//

public import Foundation

/// One day of the calendar, the same in every time zone.
///
/// The night belongs to the day before, as it does for the cards: at one
/// o'clock someone still learns "today".
public struct StudyDay: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    /// A new day of cards begins at four in the morning.
    private static let firstHour: TimeInterval = 4 * 3600

    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = Self.gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    public static func today(_ now: Date = .now, calendar: Calendar = .current) -> StudyDay {
        StudyDay(now.addingTimeInterval(-firstHour), calendar: calendar)
    }

    /// Noon, which every day has, also when the clocks change.
    public func date(in calendar: Calendar = .current) -> Date {
        Self.gregorian(calendar).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    public func adding(_ days: Int, calendar: Calendar = .current) -> StudyDay {
        let calendar = Self.gregorian(calendar)
        return StudyDay(calendar.date(byAdding: .day, value: days, to: date(in: calendar)) ?? .distantPast, calendar: calendar)
    }

    public func days(to other: StudyDay, calendar: Calendar = .current) -> Int {
        let calendar = Self.gregorian(calendar)
        return calendar.days(from: date(in: calendar), to: other.date(in: calendar))
    }

    /// 0 is Monday, as in the options of the engine.
    public func weekday(in calendar: Calendar = .current) -> Int {
        let calendar = Self.gregorian(calendar)
        return (calendar.component(.weekday, from: date(in: calendar)) + 5) % 7
    }

    public static func < (a: StudyDay, b: StudyDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    /// The months of plans are the same for everyone; only the time zone is
    /// from the settings.
    private static func gregorian(_ calendar: Calendar) -> Calendar {
        guard calendar.identifier != .gregorian else { return calendar }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian
    }
}

extension StudyDay: Codable {
    /// As "2026-12-24".
    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "No day: \(text)"))
        }
        year = parts[0]
        month = parts[1]
        day = parts[2]
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode([year, month, day].map { $0 < 10 ? "0\($0)" : "\($0)" }.joined(separator: "-"))
    }
}
