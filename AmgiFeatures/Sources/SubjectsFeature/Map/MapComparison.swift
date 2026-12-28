//
//  MapComparison.swift
//  SubjectsFeature
//

import Foundation

/// What of a map is on another one that was drawn from memory. Only the names
/// count, not the places, and small mistakes don't matter.
struct MapComparison: Equatable, Sendable {
    /// Every box with a name but the middle one, in reading order.
    let asked: [UUID]
    private(set) var found: Set<UUID>

    init(of map: MindMap, with drawn: MindMap) {
        let boxes = Self.asked(on: map)
        asked = boxes.map(\.id)
        let names = boxes.map { MapName($0) }
        let mine = drawn.boxes.filter { $0.id != drawn.middle.id }.map { MapName($0) }
        var pairs: [(score: Double, box: Int, mine: Int)] = []
        for (box, name) in names.enumerated() {
            for (number, other) in mine.enumerated() {
                let score = name.likeness(to: other)
                if score >= MapName.enough { pairs.append((score, box, number)) }
            }
        }
        // The best ones first, and each box stands for only one.
        var used: Set<Int> = [], known: Set<Int> = []
        for pair in pairs.sorted(by: { $0.score > $1.score }) where !used.contains(pair.mine) && !known.contains(pair.box) {
            used.insert(pair.mine)
            known.insert(pair.box)
        }
        found = Set(known.map { boxes[$0].id })
    }

    static func asked(on map: MindMap) -> [MapBox] {
        map.rows(all: true).map(\.box).filter { $0.id != map.middle.id && !MapName($0).isEmpty }
    }

    var missing: [UUID] { asked.filter { !found.contains($0) } }

    /// Whoever wrote it knows better than the app.
    mutating func toggle(_ id: UUID) {
        guard asked.contains(id) else { return }
        found.formSymmetricDifference([id])
    }
}

/// The words of a box, as two maps are compared.
struct MapName: Equatable, Sendable {
    /// From here on two names mean the same.
    static let enough = 0.7

    private let words: [String]
    private let formula: String?

    init(_ box: MapBox) {
        var text = box.title, formula: String?
        for part in box.parts {
            switch part.content {
            case .words(let words):
                if text.isEmpty { text = words.lines.first.map { $0.parts.map { $0.formula == nil ? $0.text : " " }.joined() } ?? "" }
                formula = formula ?? words.formulas.first?.tex
            case .formula(let tex, _): formula = formula ?? tex
            case .picture, .writing, .derivation: break
            }
        }
        self.init(text, formula: formula)
    }

    init(_ text: String, formula: String? = nil) {
        words = SearchText.folded(text).split { !$0.isLetter && !$0.isNumber }.map { Self.stem(String($0)) }
        self.formula = formula.map(Self.plain).flatMap { $0.isEmpty ? nil : $0 }
    }

    var isEmpty: Bool { words.isEmpty && formula == nil }

    /// From 0 to 1.
    func likeness(to other: MapName) -> Double {
        guard !words.isEmpty, !other.words.isEmpty else {
            guard let formula, let same = other.formula else { return 0 }
            return Self.likeness(Array(formula), Array(same))
        }
        if words == other.words { return 1 }
        let isShort = isShort(for: other) || other.isShort(for: self)
        return max(sameWords(as: other), isShort ? 0.9 : 0, letters(of: other))
    }

    // MARK: Ways to be the same

    /// "Monte Carlo" and "Monte Carlo methods": more than half of the words of
    /// the longer name, and all of the shorter one.
    private func sameWords(as other: MapName) -> Double {
        let mine = Set(words), others = Set(other.words), both = mine.filter { word in others.contains { Self.isSame(word, $0) } }.count
        guard both == min(mine.count, others.count) else { return 0 }
        let share = Double(both) / Double(max(mine.count, others.count))
        return share > 0.5 ? 0.7 + 0.25 * share : 0
    }

    /// "MC" for "Monte Carlo".
    private func isShort(for other: MapName) -> Bool {
        guard words.count == 1, words[0].count > 1, other.words.count > 1 else { return false }
        return words[0] == Self.stem(String(other.words.compactMap(\.first)))
    }

    /// "Base line" for "Baseline", and a letter that was read or written wrong.
    private func letters(of other: MapName) -> Double {
        if words.joined() == other.words.joined() { return 0.95 }
        return words.count == other.words.count && zip(words, other.words).allSatisfy(Self.isSame) ? 0.85 : 0
    }

    /// In a short word one letter makes another word, "SGD" and "SAD", and in
    /// a long one two do: "Exploration" and "Exploitation".
    private static func isSame(_ word: String, _ other: String) -> Bool {
        if word == other { return true }
        let length = min(word.count, other.count)
        return length > 4 && distance(Array(word), Array(other)) <= (length > 11 ? 2 : 1)
    }

    /// One and many are the same.
    private static func stem(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    /// Without what only changes how a formula looks.
    private static func plain(_ tex: String) -> String {
        var text = tex
        for command in ["\\left", "\\right", "\\mathrm", "\\text", "\\,", "\\;", "\\!", "\\ "] { text = text.replacingOccurrences(of: command, with: "") }
        return text.filter { !$0.isWhitespace && !"{}".contains($0) }
    }

    private static func likeness(_ first: [Character], _ second: [Character]) -> Double {
        let longest = max(first.count, second.count)
        guard longest > 0 else { return 0 }
        return 1 - Double(distance(first, second)) / Double(longest)
    }

    /// How many letters have to be changed.
    private static func distance(_ first: [Character], _ second: [Character]) -> Int {
        guard !first.isEmpty, !second.isEmpty else { return max(first.count, second.count) }
        var row = Array(0...second.count)
        for (line, letter) in first.enumerated() {
            var corner = row[0]
            row[0] = line + 1
            for (place, other) in second.enumerated() {
                let above = row[place + 1]
                row[place + 1] = min(corner + (letter == other ? 0 : 1), above + 1, row[place] + 1)
                corner = above
            }
        }
        return row[second.count]
    }
}
