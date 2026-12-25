//
//  SignDecoder.swift
//  Handwriting
//

import Foundation

/// Goes from the numbers of a reader to signs, one after the other.
struct SignDecoder {
    /// The signs that the reader knows, or pieces of LaTeX. The first four are
    /// not part of a formula, and an empty one is never taken.
    let known: [String]
    var learned = LearnedSigns()

    static let end = 2
    private static let firstSign = 4
    private(set) var signs: [ReadSign] = []
    private(set) var tokens: [Int] = []

    init(known: [String], learned: LearnedSigns = LearnedSigns()) {
        self.known = known
        self.learned = learned
    }

    /// `scores` are those of the same place in several pictures of the same
    /// writing. Returns the token to go on with, or `nil` at the end.
    mutating func add(_ scores: [[Float]]) -> Int? {
        let chances = Self.mean(scores)
        let usable = known.indices.filter { $0 < Self.firstSign || !known[$0].isEmpty }
        guard chances.count >= known.count, let best = usable.max(by: { chances[$0] < chances[$1] }) else { return nil }
        let ranked = usable.filter { $0 >= Self.firstSign && $0 != best && chances[$0] > chances[best] - 7 }
            .sorted { chances[$0] > chances[$1] }.prefix(6)
        var chosen = best
        if best >= Self.firstSign {
            // What someone corrected often enough wins from now on.
            var most = 0.0
            for other in ranked {
                let better = Double(chances[other] - chances[best]) + learned.bonus(from: name(best), to: name(other))
                if better > most { (most, chosen) = (better, other) }
            }
        }
        guard chosen != Self.end, chosen >= Self.firstSign else { return nil }
        tokens.append(chosen)
        signs.append(ReadSign(
            known[chosen], sureness: sureness(of: chosen, best: best, among: ranked, chances),
            others: ([best] + ranked).filter { $0 != chosen && exp(chances[$0]) > 0.01 }.prefix(4).map { known[$0] }
        ))
        return repeats() ? nil : chosen
    }

    /// With what was learned: a "v" that is always meant as "V" is no doubt.
    private func sureness(of chosen: Int, best: Int, among ranked: ArraySlice<Int>, _ chances: [Float]) -> Double {
        guard best >= Self.firstSign else { return Double(exp(chances[chosen])) }
        let bonuses = ranked.map { learned.bonus(from: name(best), to: name($0)) }
        let more = zip(ranked, bonuses).reduce(0) { $0 + Double(exp(chances[$1.0])) * (exp($1.1) - 1) }
        let own = zip(ranked, bonuses).first { $0.0 == chosen }?.1 ?? 0
        return Double(exp(chances[chosen])) * exp(own) / (1 + more)
    }

    /// As it stands in the formula: "alpha" after a backslash is `\alpha`.
    private func name(_ token: Int) -> String {
        let text = known[token].trimmingCharacters(in: .whitespaces)
        guard let last = signs.last?.text, last.hasSuffix("\\"), !last.hasSuffix("\\\\"), text.first?.isLetter == true else { return text }
        return "\\" + text
    }

    /// The logarithm of the chance of each sign, the mean of all pictures.
    private static func mean(_ scores: [[Float]]) -> [Float] {
        guard var sum = scores.first.map({ [Float](repeating: 0, count: $0.count) }) else { return [] }
        for one in scores {
            let most = one.max() ?? 0
            let total = log(one.reduce(0) { $0 + exp($1 - most) })
            for place in sum.indices { sum[place] += one[place] - most - total }
        }
        return sum.map { $0 / Float(scores.count) }
    }

    /// When a reader is lost it writes the same signs again and again. Only the
    /// first time counts.
    private mutating func repeats() -> Bool {
        for length in 1...12 {
            let times = switch length {
            case 1: 12
            case 2: 6
            default: 4
            }
            guard tokens.count >= length * times else { continue }
            let end = tokens.suffix(length * times), part = Set(end.suffix(length))
            guard zip(end, end.dropFirst(length)).allSatisfy({ $0 == $1 }), length == 1 || part.count > 1 else { continue }
            // A row of dots or zeros can be long.
            if length == 1, [".", "0", "-", "\\cdot"].contains(known[tokens[tokens.count - 1]]) { continue }
            tokens.removeLast(length * (times - 1))
            signs.removeLast(length * (times - 1))
            return true
        }
        return false
    }
}
