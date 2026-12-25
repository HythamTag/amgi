//
//  KnownFormulas.swift
//  Handwriting
//

import Foundation
import Synchronization

/// The formulas that someone has already, in their cards for example. What
/// they write by hand is often one of these. So a bad reading can still find
/// the right one.
package struct KnownFormulas: Sendable {
    package struct Match: Equatable, Sendable {
        package let tex: String
        /// 0 for the same formula, 1 for one with nothing in common.
        package let distance: Double
    }

    private struct Entry: Sendable {
        let tex: String
        /// A number for each sign, in the order of the formula.
        let signs: [Int32]
        /// The same numbers, sorted.
        let bag: [Int32]
    }

    private var numbers: [String: Int32] = [:]
    private var entries: [Entry] = []
    private var known: Set<[Int32]> = []

    package init(_ texts: some Sequence<String> = []) { add(texts) }

    package var count: Int { entries.count }

    /// A letter alone is no formula that is worth to know, and pages of it
    /// are none that anybody writes in one line.
    private static let lengths = 3...160

    package mutating func add(_ texts: some Sequence<String>) {
        for tex in texts {
            let signs = TeXSigns.split(tex)
            add(signs, tex.trimmingCharacters(in: .whitespacesAndNewlines))
            for step in FormulaShape.steps(of: signs) { add(step, TeXSigns.joined(step)) }
        }
    }

    private mutating func add(_ signs: [String], _ tex: String) {
        let shape = FormulaShape.of(signs)
        guard Self.lengths.contains(shape.count) else { return }
        let signs = shape.map { sign in
            let number = numbers[sign.text] ?? Int32(numbers.count)
            numbers[sign.text] = number
            return number
        }
        guard known.insert(signs).inserted else { return }
        entries.append(Entry(tex: tex, signs: signs, bag: signs.sorted()))
    }

    // MARK: Which one is meant

    /// The most alike first.
    package func nearest(to read: [ReadSign], most: Int = 3, within limit: Double = 0.6) -> [Match] {
        let shape = self.shape(of: read)
        return places(near: shape.map(\.number), within: limit).prefix(most).map { Match(tex: entries[$0.place].tex, distance: $0.distance) }
    }

    /// The formula that is meant, where that is clear. Everything else stays
    /// as it was read.
    package func fitted(_ read: [ReadSign]) -> [ReadSign] {
        let new = whole(read)
        // In a list the dash before a formula belongs to the list.
        guard new == read, let first = read.first, Self.dashes.contains(first.text) else { return new }
        return [first] + whole(Array(read.dropFirst()))
    }

    private static let dashes: Set<String> = ["-", "\\cdot", "\\bullet"]

    private func whole(_ read: [ReadSign]) -> [ReadSign] {
        let shape = self.shape(of: read), found = places(near: shape.map(\.number), within: Self.near)
        guard let best = found.first else { return read }
        // Nobody reads a whole formula of a card by accident.
        if best.distance == 0 { return read.map { ReadSign($0.text, sureness: max($0.sureness, 0.95), others: $0.others) } }
        // Two that are equally near: only someone who knows can say which.
        if found.count > 1, found[1].distance <= best.distance { return read }
        // Something that was read clearly is meant, even when no card has it.
        let changed = Self.changed(shape.map(\.number), entries[best.place].signs)
        guard changed.allSatisfy({ read[shape[$0].place].sureness < Self.clear }) else { return read }
        var signs = TeXSigns.split(entries[best.place].tex).map { ReadSign($0) }
        for (new, old) in SignPairs(from: signs.map(\.text), to: read.map(\.text)).replaced {
            signs[new].sureness = 0.8
            signs[new].others = [read[old].text]
        }
        return signs
    }

    private static let near = 0.2
    private static let clear = 0.9

    private func shape(of read: [ReadSign]) -> [(number: Int32, place: Int)] {
        FormulaShape.of(read.map(\.text)).map { (numbers[$0.text] ?? -1, $0.place) }
    }

    /// First those with about the same signs, then of these the ones with the
    /// same order.
    private func places(near signs: [Int32], within limit: Double) -> [(place: Int, distance: Double)] {
        guard Self.lengths.contains(signs.count) else { return [] }
        let bag = signs.sorted()
        var close: [(place: Int, likeness: Double)] = []
        for (place, entry) in entries.enumerated() {
            let longer = Double(max(entry.signs.count, signs.count))
            // It would be too far away whatever the order is.
            guard Double(abs(entry.signs.count - signs.count)) <= limit * longer else { continue }
            let shared = Double(Self.shared(bag, entry.bag))
            guard longer - shared <= limit * longer else { continue }
            close.append((place, 2 * shared / Double(entry.signs.count + signs.count)))
        }
        return close.sorted { ($0.likeness, $1.place) > ($1.likeness, $0.place) }.prefix(200)
            .map { ($0.place, Self.distance(signs, entries[$0.place].signs)) }
            .filter { $0.1 <= limit }
            .sorted { ($0.1, $0.0) < ($1.1, $1.0) }
    }

    private static func shared(_ first: [Int32], _ second: [Int32]) -> Int {
        var one = 0, two = 0, count = 0
        while one < first.count, two < second.count {
            if first[one] == second[two] { (one, two, count) = (one + 1, two + 1, count + 1) } else if first[one] < second[two] { one += 1 } else { two += 1 }
        }
        return count
    }

    private static func distance(_ first: [Int32], _ second: [Int32]) -> Double {
        var row = Array(0...second.count)
        for (number, sign) in first.enumerated() {
            var corner = row[0]
            row[0] = number + 1
            for place in 1...second.count {
                let above = row[place]
                row[place] = min(above + 1, row[place - 1] + 1, corner + (sign == second[place - 1] ? 0 : 1))
                corner = above
            }
        }
        return Double(row[second.count]) / Double(max(first.count, second.count))
    }

    /// Places in the first one that are not in the second one.
    private static func changed(_ first: [Int32], _ second: [Int32]) -> [Int] {
        second.difference(from: first).removals.map { if case .remove(let place, _, _) = $0 { place } else { 0 } }
    }
}

package extension ReadLine {
    func corrected(_ tex: String) -> ReadLine {
        var line = self
        line.kind = .formula
        line.signs = TeXSigns.split(tex).map { ReadSign($0) }
        return line
    }

    /// Formulas to choose from, when it is not clear which one was meant.
    func guesses(among formulas: KnownFormulas) -> [String] {
        guard kind == .formula, !signs.isEmpty else { return [] }
        let near = formulas.nearest(to: signs, within: isUnsure ? 0.6 : 0.2)
        return near.first?.distance == 0 ? [] : near.map(\.tex)
    }
}

/// The ones of the open collection, and its words that no dictionary has.
package final class KnownFormulaStore: Sendable {
    package static let shared = KnownFormulaStore()

    private let all = Mutex(KnownFormulas())
    private let words = Mutex<[String]>([])

    package init() {}

    package var formulas: KnownFormulas { all.withLock { $0 } }

    package func set(_ formulas: KnownFormulas) { all.withLock { $0 = formulas } }

    package var names: [String] { words.withLock { $0 } }

    package func set(names: [String]) { words.withLock { $0 = names } }

    package func add(_ texts: [String]) {
        guard !texts.isEmpty else { return }
        all.withLock { $0.add(texts) }
    }
}
