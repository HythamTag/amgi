//
//  ExamMaker.swift
//  SubjectsFeature
//

import Foundation

/// Makes an exam from cards. No database here, so that it can be tested.
enum ExamMaker {
    /// The cards of one lecture or part.
    struct Pool: Equatable, Sendable {
        let topic: String
        /// Studied before, in any order.
        var seen: [Int64]
        /// Of those, what was missed lately.
        var weak: Set<Int64> = []
        var new: [Int64] = []

        var count: Int { seen.count + new.count }
    }

    struct Choice: Equatable, Sendable {
        let note: Int64
        let topic: String
    }

    /// What a topic still has, in the order in which it is asked.
    private struct Rest {
        let topic: String
        var weak: [Int64]
        var known: [Int64]
        var new: [Int64]
        var taken = 0

        mutating func next(isNew: Bool) -> Int64? {
            if isNew { return new.popLast() }
            return taken % 3 != 2 ? weak.popLast() ?? known.popLast() : known.popLast() ?? weak.popLast()
        }
    }

    /// Every topic gets its turn, so that an exam is about all of them. New
    /// cards come only when there are not enough others.
    /// - Parameter prefersWeak: two of three questions are ones that were
    ///   missed lately, as long as there are some.
    static func choose(
        _ count: Int, from pools: [Pool], prefersWeak: Bool, using random: inout some RandomNumberGenerator
    ) -> [Choice] {
        var rest = pools.filter { $0.count > 0 }.map { pool in
            let weak = prefersWeak ? pool.seen.filter(pool.weak.contains) : []
            let known = prefersWeak ? pool.seen.filter { !pool.weak.contains($0) } : pool.seen
            return Rest(topic: pool.topic, weak: weak.shuffled(using: &random), known: known.shuffled(using: &random), new: pool.new.shuffled(using: &random))
        }
        .shuffled(using: &random)
        var chosen: [Choice] = [], used: Set<Int64> = []
        for usesNew in [false, true] {
            var isStuck = false
            while chosen.count < count, !isStuck {
                isStuck = true
                for index in rest.indices where chosen.count < count {
                    // The same card can be in two pools.
                    while let note = rest[index].next(isNew: usesNew) {
                        guard used.insert(note).inserted else { continue }
                        chosen.append(Choice(note: note, topic: rest[index].topic))
                        rest[index].taken += 1
                        isStuck = false
                        break
                    }
                }
            }
        }
        // The questions of one lecture stand together, as on a real sheet.
        let order = Dictionary(pools.enumerated().reversed().map { ($0.element.topic, $0.offset) }) { first, _ in first }
        return chosen.enumerated().sorted { (order[$0.element.topic] ?? 0, $0.offset) < (order[$1.element.topic] ?? 0, $1.offset) }.map(\.element)
    }

    /// A long answer is worth more than a short one.
    static func weight(answer: String) -> Double {
        let words = Double(answer.split(whereSeparator: \.isWhitespace).count)
        return min(max(2 + words / 20, 2), 8)
    }

    /// Whole points that add up to `total`; every question has at least one.
    static func points(_ weights: [Double], total: Int) -> [Double] {
        guard !weights.isEmpty else { return [] }
        let all = weights.reduce(0, +), spare = Double(max(total - weights.count, 0))
        let exact = weights.map { all > 0 ? $0 / all * spare : 0 }
        var points = exact.map { $0.rounded(.down) }
        var missing = Int(spare) - Int(points.reduce(0, +))
        for index in exact.indices.sorted(by: { exact[$0] - points[$0] > exact[$1] - points[$1] }) where missing > 0 {
            points[index] += 1
            missing -= 1
        }
        return points.map { $0 + 1 }
    }
}
