//
//  MemoryCurve.swift
//  AppShared
//

import AnkiKit
import Foundation

/// How the chance to remember a card fell after every answer, up to now.
struct MemoryCurve: Equatable {
    struct Point: Equatable {
        let date: Date
        /// From 0 to 1.
        let chance: Double
    }

    /// One line from each answer to the next one.
    let lines: [[Point]]

    init(_ info: CardInfo, now: Date = .now) {
        // Changes by hand are no memory, and neither are answers before a reset.
        let answers = info.history.filter { $0.rating != nil && $0.memory != nil && $0.date < now }.sorted { $0.date < $1.date }
        lines = answers.indices.compactMap { place in
            let start = answers[place].date, end = place + 1 < answers.count ? answers[place + 1].date : now
            guard let memory = answers[place].memory, memory.stabilityDays > 0, end > start else { return nil }
            let steps = 24
            return (0...steps).map { step in
                let date = start.addingTimeInterval(end.timeIntervalSince(start) * Double(step) / Double(steps))
                return Point(date: date, chance: Self.chance(after: date.timeIntervalSince(start) / 86_400, memory.stabilityDays, decay: info.decay))
            }
        }
    }

    /// The forgetting curve of FSRS: 90 % after `stability` days.
    static func chance(after days: Double, _ stability: Double, decay: Double?) -> Double {
        let power = -max(decay ?? 0.5, 0.01), factor = pow(0.9, 1 / power) - 1
        return pow(1 + factor * max(days, 0) / stability, power)
    }
}

/// Why the scheduler shows a card now, in one or two sentences.
enum WhyNow: Equatable {
    case new
    /// Still in the short steps of minutes.
    case learning
    case right(chance: Double, goal: Double)
    /// Forgetting is already likelier than wished.
    case late(chance: Double, goal: Double)
    /// Before its day, for an exam or by hand.
    case early(chance: Double, goal: Double)

    init?(_ info: CardInfo) {
        let answers = info.history.filter { $0.rating != nil }
        guard let last = answers.max(by: { $0.date < $1.date }) else {
            self = .new
            return
        }
        if info.intervalDays == 0, last.interval < 86_400 {
            self = .learning
            return
        }
        guard let chance = info.retrievability, let goal = info.goal, goal > 0 else { return nil }
        self = chance > goal + 0.02 ? .early(chance: chance, goal: goal)
            : chance < goal - 0.05 ? .late(chance: chance, goal: goal) : .right(chance: chance, goal: goal)
    }
}
