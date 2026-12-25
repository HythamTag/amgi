//
//  LearnedSigns.swift
//  Handwriting
//

import Foundation

/// What the app learned about someone's hand: which sign was read wrong, and
/// what it was in truth.
package struct LearnedSigns: Codable, Equatable, Sendable {
    package struct Fix: Codable, Hashable, Identifiable, Sendable {
        /// What the reader saw.
        package var read: String
        package var meant: String
        package var times: Int
        /// How often the reader was right with this sign.
        package var kept = 0

        package var id: String { "\(read) \(meant)" }
    }

    package private(set) var fixes: [Fix] = []

    package init() {}

    /// The most frequent first.
    package var sorted: [Fix] { fixes.sorted { ($0.times, $1.id) > ($1.times, $0.id) } }

    package mutating func note(read: String, meant: String) {
        guard read != meant else { return }
        if let place = fixes.firstIndex(where: { $0.read == read && $0.meant == meant }) {
            fixes[place].times += 1
        } else {
            fixes.append(Fix(read: read, meant: meant, times: 1))
        }
    }

    /// The reader was right: a correction counts less then.
    package mutating func noteKept(_ signs: [String]) {
        for place in fixes.indices { fixes[place].kept += signs.count { $0 == fixes[place].read } }
    }

    /// Of a sign that was corrected before. The other way round it can only
    /// get less likely.
    func bonus(from read: String, to meant: String) -> Double {
        guard let fix = fixes.first(where: { $0.read == read && $0.meant == meant }) else { return 0 }
        return min(max(log((Double(fix.times) + 0.5) / (Double(fix.kept) + 0.5)) + 0.5, 0), 4)
    }

    /// For a reader that only says what it saw.
    func applied(to signs: [ReadSign]) -> [ReadSign] {
        signs.map { sign in
            guard let meant = sure(for: sign.text) else { return sign }
            return ReadSign(meant, sureness: 0.5, others: [sign.text] + sign.others)
        }
    }

    /// So many corrections and hardly ever right that it must be this one.
    func sure(for read: String) -> String? {
        fixes.first { $0.read == read && $0.times >= 3 && $0.times >= $0.kept * 4 }?.meant
    }
}
