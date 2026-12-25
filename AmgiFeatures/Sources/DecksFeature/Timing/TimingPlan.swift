//
//  TimingPlan.swift
//  DecksFeature
//

import AnkiKit
import AppCore
import Foundation

/// When the cards of a deck come back, in the words of the Timing page.
///
/// The engine only knows single options. Which of the four ways was chosen,
/// and what the options were before, is kept in the free part of the options
/// (`TimingMark`), which syncs to every device.
struct TimingPlan: Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        /// The engine finds the best day for every card.
        case automatic
        /// The same, with a number of new cards until a day.
        case goal
        /// The same, but no card comes back after the exam.
        case exam
        /// Fixed times, one after the other.
        case own
    }

    /// What a miss does to a card that was past the last time.
    enum Miss: String, Codable, CaseIterable, Sendable {
        case startOver
        case shortRepeat
    }

    var kind = Kind.automatic
    var times = Self.suggestedTimes
    /// After the last time: stay there, or let the engine plan on.
    var staysAtLast = true
    var miss = Miss.startOver
    /// How many of 100 cards should be right when they come back.
    var sureness = 90
    var newPerDay = 20
    var repeatsPerDay = 200
    /// Monday first.
    var days = StudyDays.fullWeek
    var exam: Date?
    /// Days between the last new card and the exam.
    var quietDays = 7
    var goal: StudyGoal?

    static let suggestedTimes = [
        TimeStep(10, .minutes), TimeStep(1, .days), TimeStep(3, .days),
        TimeStep(7, .days), TimeStep(14, .days), TimeStep(30, .days),
    ]
    static let surenessRange = 70...97

    init() {}
}

// MARK: - From the options

extension TimingPlan {
    init(_ config: DeckConfig.Config) {
        let mark = TimingMark(in: config.other)
        kind = mark?.kind ?? .automatic
        if kind == .own, config.learnSteps.count > 1 {
            times = config.learnSteps.dropFirst().map(TimeStep.init(minutes:))
        }
        staysAtLast = mark?.staysAtLast ?? true
        miss = mark?.miss ?? .startOver
        sureness = Self.percent(mark?.sureness ?? config.desiredRetention)
        newPerDay = config.newPerDay
        repeatsPerDay = config.reviewsPerDay
        days = Self.days(config.easyDaysPercentages)
        exam = mark?.exam
        quietDays = mark?.quietDays ?? 7
        goal = mark?.goal
    }

    private static func days(_ percentages: [Float]) -> [DayLoad] {
        guard percentages.count == 7 else { return Array(repeating: .full, count: 7) }
        return percentages.map { $0 >= 1 ? .full : $0 <= 0 ? .little : .half }
    }

    private static func percent(_ retention: Float) -> Int {
        guard retention > 0 else { return 90 }
        return min(max(Int((retention * 100).rounded()), surenessRange.lowerBound), surenessRange.upperBound)
    }
}

// MARK: - To the options

extension TimingPlan {
    /// The options that make the engine follow this plan.
    ///
    /// What the Timing page can't show, or only roughly, stays as it is in
    /// `config` until it is changed there.
    func applied(to config: DeckConfig.Config, now: Date = .now, calendar: Calendar = .current) -> DeckConfig.Config {
        let mark = TimingMark(in: config.other)
        let before = mark?.before ?? .init(config)
        var result = config
        result.newPerDay = newPerDay
        result.reviewsPerDay = repeatsPerDay
        if days != Self.days(config.easyDaysPercentages) {
            result.easyDaysPercentages = days.map { [1, 0.5, 0][$0.rawValue] }
        }
        if mark != nil { before.restore(to: &result) }
        let stored = mark?.sureness ?? config.desiredRetention
        let retention = Self.percent(stored) == sureness ? stored : Float(sureness) / 100
        result.desiredRetention = retention

        switch kind {
        case .automatic:
            result.other = TimingMark.removed(from: config.other)
            return result
        case .goal: break
        case .exam:
            if let exam {
                // A card answered today comes back before the exam day.
                let left = calendar.days(from: now, to: exam)
                result.maximumReviewInterval = min(before.maximumInterval, max(1, left - 1))
            }
        case .own:
            applyTimes(to: &result)
        }
        result.other = TimingMark(
            kind: kind, staysAtLast: staysAtLast, miss: miss, sureness: retention,
            exam: exam, quietDays: quietDays, goal: goal, before: before, day: TimingMark.day(now, calendar: calendar)
        ).written(to: config.other)
        return result
    }

    /// The first step of the engine is the time after a wrong answer; a first
    /// right answer takes the second. So the first time stands there twice.
    private func applyTimes(to config: inout DeckConfig.Config) {
        guard let first = times.first, let last = times.last else { return }
        let steps = [first.minutes] + times.map(\.minutes)
        config.learnSteps = steps
        config.relearnSteps = switch miss {
        case .startOver: steps
        case .shortRepeat: [10, Float(TimeStep.Unit.days.rawValue)]
        }
        let lastDays = max(1, last.days)
        if staysAtLast {
            config.maximumReviewInterval = lastDays
            // Long gaps, all cut to the last time.
            config.desiredRetention = Float(Self.surenessRange.lowerBound) / 100
            config.minimumLapseInterval = lastDays
            config.graduatingIntervalGood = lastDays
            config.graduatingIntervalEasy = lastDays
        } else {
            config.graduatingIntervalGood = lastDays * 2
            config.graduatingIntervalEasy = lastDays * 3
        }
    }
}

// MARK: - What is kept beside the options

/// The part of the options that only this app reads.
struct TimingMark: Codable, Equatable, Sendable {
    /// The options that a plan replaces, to bring them back.
    struct Before: Codable, Equatable, Sendable {
        let learnSteps: [Float]
        let relearnSteps: [Float]
        let maximumInterval: Int
        let minimumLapseInterval: Int
        let graduatingGood: Int
        let graduatingEasy: Int
        /// Only a goal and an exam plan change this by themselves.
        let newPerDay: Int?
    }

    var kind: TimingPlan.Kind
    var staysAtLast: Bool?
    var miss: TimingPlan.Miss?
    var sureness: Float?
    var exam: Date?
    var quietDays: Int?
    var goal: StudyGoal?
    var before: Before?
    /// The day of the last change, as year-month-day.
    var day: String?

    private static let key = "amgiTiming"

    /// `nil` for options that no plan has changed, and for a mark of a newer
    /// version that this one can't read.
    init?(in other: Data) {
        guard let all = Self.dictionary(other), let value = all[Self.key],
              let data = try? JSONSerialization.data(withJSONObject: value),
              let mark = try? Self.decoder.decode(Self.self, from: data) else { return nil }
        self = mark
    }

    init(
        kind: TimingPlan.Kind, staysAtLast: Bool, miss: TimingPlan.Miss, sureness: Float,
        exam: Date?, quietDays: Int, goal: StudyGoal?, before: Before, day: String
    ) {
        self.kind = kind
        self.staysAtLast = staysAtLast
        self.miss = miss
        self.sureness = sureness
        self.exam = exam
        self.quietDays = quietDays
        self.goal = goal
        self.before = before
        self.day = day
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return [parts.year, parts.month, parts.day].map { String($0 ?? 0) }.joined(separator: "-")
    }

    /// Add-ons keep their data in the same place; it stays.
    func written(to other: Data) -> Data {
        guard let data = try? Self.encoder.encode(self), let value = try? JSONSerialization.jsonObject(with: data) else { return other }
        var all = Self.dictionary(other) ?? [:]
        all[Self.key] = value
        return (try? JSONSerialization.data(withJSONObject: all, options: .sortedKeys)) ?? other
    }

    static func removed(from other: Data) -> Data {
        guard var all = dictionary(other), all.removeValue(forKey: key) != nil else { return other }
        guard !all.isEmpty else { return Data() }
        return (try? JSONSerialization.data(withJSONObject: all, options: .sortedKeys)) ?? other
    }

    private static func dictionary(_ other: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: other) as? [String: Any]
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

extension TimingMark.Before {
    init(_ config: DeckConfig.Config) {
        self.init(
            learnSteps: config.learnSteps, relearnSteps: config.relearnSteps,
            maximumInterval: config.maximumReviewInterval, minimumLapseInterval: config.minimumLapseInterval,
            graduatingGood: config.graduatingIntervalGood, graduatingEasy: config.graduatingIntervalEasy,
            newPerDay: config.newPerDay
        )
    }

    func restore(to config: inout DeckConfig.Config) {
        config.learnSteps = learnSteps
        config.relearnSteps = relearnSteps
        config.maximumReviewInterval = maximumInterval
        config.minimumLapseInterval = minimumLapseInterval
        config.graduatingIntervalGood = graduatingGood
        config.graduatingIntervalEasy = graduatingEasy
    }
}
