//
//  SearchWords.swift
//  SubjectsFeature
//

import Foundation

/// A text as the search compares it: no capitals, no accents, and θ is the
/// same as "theta".
struct SearchText: Sendable {
    /// As someone reads it, in one line.
    let shown: String
    private let bytes: [UInt8]

    /// How a word may stand there. A short one only where a word starts: "RL"
    /// is not in "early". And slide 4 is not slide 40.
    fileprivate enum Fit {
        case inside, start, whole

        init(_ word: String) {
            self = word.allSatisfy(\.isNumber) ? .whole : word.count > 3 ? .inside : .start
        }
    }

    init(_ text: String) {
        shown = Self.oneLine(text)
        bytes = Array(Self.folded(shown).utf8)
    }

    /// Slides break words at the end of a line, and some PDFs have one sign
    /// for "fi".
    static func oneLine(_ text: String) -> String {
        var rows: [String] = []
        for row in text.precomposedStringWithCompatibilityMapping.split(whereSeparator: \.isNewline) {
            let row = row.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard let first = row.first else { continue }
            if let last = rows.last, last.hasSuffix("-"), first.isLowercase, last.dropLast().last?.isLetter == true {
                rows[rows.count - 1] = last.dropLast() + row
            } else {
                rows.append(row)
            }
        }
        return rows.joined(separator: " ")
    }

    static func folded(_ text: String) -> String {
        var folded = ""
        for sign in text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased() {
            if let name = PageWords.greek[sign] {
                folded += " \(name) "
            } else if sign == "ß" {
                folded += "ss"
            } else {
                folded.append(sign)
            }
        }
        return folded
    }

    /// Where a word begins.
    fileprivate func places(of word: [UInt8], _ fit: Fit) -> [Int] {
        guard let first = word.first, bytes.count >= word.count else { return [] }
        var places: [Int] = [], place = 0
        let last = bytes.count - word.count
        while place <= last {
            if bytes[place] == first, fit == .inside || isStart(place), bytes[place..<(place + word.count)].elementsEqual(word),
               fit != .whole || isEnd(place + word.count) {
                places.append(place)
                place += word.count
            } else {
                place += 1
            }
        }
        return places
    }

    fileprivate func isStart(_ place: Int) -> Bool { place == 0 || !isLetter(bytes[place - 1]) }
    private func isEnd(_ place: Int) -> Bool { place == bytes.count || !isLetter(bytes[place]) }

    /// Also a digit, and a part of a letter that takes several bytes.
    private func isLetter(_ byte: UInt8) -> Bool {
        byte >= 0x80 || (0x30...0x39).contains(byte) || (0x61...0x7A).contains(byte)
    }

    var words: [Substring] { String(decoding: bytes, as: UTF8.self).split { !$0.isLetter && !$0.isNumber } }
}

/// What someone looks for. All words have to be there, in any order.
struct SearchQuery: Equatable, Sendable {
    let text: String
    /// As in `SearchText`.
    let words: [String]
    private let bytes: [[UInt8]]
    private let phrase: [UInt8]

    /// `nil` when there is too little to look for.
    init?(_ text: String) {
        let text = SearchText.oneLine(text).trimmingCharacters(in: .whitespacesAndNewlines)
        let all = SearchText.folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard all.contains(where: { $0.count > 1 }) else { return nil }
        // One letter alone is everywhere.
        let words = all.filter { $0.count > 1 || $0.allSatisfy(\.isNumber) }
        self.text = text
        self.words = words
        bytes = words.map { Array($0.utf8) }
        phrase = Array(SearchText.folded(text).trimmingCharacters(in: .whitespaces).utf8)
    }

    /// How well a text fits. `nil` when one of the words is missing.
    func score(_ text: SearchText) -> Double? {
        var score = 0.0
        for (word, letters) in zip(words, bytes) {
            let places = text.places(of: letters, .init(word))
            guard let first = places.first else { return nil }
            score += log2(1 + Double(places.count)) + (places.contains(where: text.isStart) ? 2 : 0)
            // A slide starts with its title: what stands there it is about.
            if first < 60 { score += 3 }
        }
        if words.count > 1, !text.places(of: phrase, .inside).isEmpty { score += 6 }
        return score
    }

    // MARK: Showing

    /// The words as someone typed them, for marking them.
    private var typed: [String] { text.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 || $0.allSatisfy(\.isNumber) } }

    func ranges(in shown: String) -> [Range<String.Index>] {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return typed.flatMap { word -> [Range<String.Index>] in
            var found: [Range<String.Index>] = [], start = shown.startIndex
            while start < shown.endIndex, let range = shown.range(of: word, options: options, range: start..<shown.endIndex) {
                let fit = SearchText.Fit(word)
                let isStart = range.lowerBound == shown.startIndex || !isLetter(shown[shown.index(before: range.lowerBound)])
                let isEnd = range.upperBound == shown.endIndex || !isLetter(shown[range.upperBound])
                if fit == .inside || isStart && (fit == .start || isEnd) { found.append(range) }
                start = range.upperBound
            }
            return found
        }
        .sorted { $0.lowerBound < $1.lowerBound }
    }

    private func isLetter(_ sign: Character) -> Bool { sign.isLetter || sign.isNumber }

    /// A few words around the first place.
    func piece(of shown: String, before: Int = 30, length: Int = 140) -> String {
        guard let first = ranges(in: shown).first else { return String(shown.prefix(length)) }
        var start = shown.index(first.lowerBound, offsetBy: -before, limitedBy: shown.startIndex) ?? shown.startIndex
        // Not in the middle of a word.
        if start > shown.startIndex, let space = shown[start..<first.lowerBound].firstIndex(of: " ") { start = shown.index(after: space) }
        let piece = shown[start...].prefix(length)
        return (start > shown.startIndex ? "… " : "") + piece + (piece.endIndex < shown.endIndex ? " …" : "")
    }

    // MARK: A slip of the pen

    /// The nearest words that are there, when nothing was found.
    func corrected(with known: [String: Int]) -> String? {
        var changed = false
        let new = words.map { word -> String in
            guard known[word] == nil, let near = Self.nearest(to: word, in: known) else { return word }
            changed = true
            return near
        }
        return changed ? new.joined(separator: " ") : nil
    }

    private static func nearest(to word: String, in known: [String: Int]) -> String? {
        let letters = Array(word.utf8), most = letters.count < 4 ? 0 : letters.count < 7 ? 1 : 2
        guard most > 0 else { return nil }
        var best: (word: String, distance: Int, count: Int)?
        for (other, count) in known where abs(other.utf8.count - letters.count) <= most {
            let distance = distance(letters, Array(other.utf8), most: best.map(\.distance) ?? most)
            guard distance <= most else { continue }
            if best.map({ (distance, -count, other) < ($0.distance, -$0.count, $0.word) }) ?? true { best = (other, distance, count) }
        }
        return best?.word
    }

    /// How many letters are missing, wrong, too many or changed places.
    private static func distance(_ a: [UInt8], _ b: [UInt8], most: Int) -> Int {
        var older: [Int] = [], old = Array(0...b.count)
        for i in 1...a.count {
            var new = [i]
            for j in 1...max(b.count, 1) where j <= b.count {
                let isSame = a[i - 1] == b[j - 1]
                var least = min(old[j] + 1, new[j - 1] + 1, old[j - 1] + (isSame ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { least = min(least, older[j - 2] + 1) }
                new.append(least)
            }
            if (new.min() ?? 0) > most { return most + 1 }
            older = old
            old = new
        }
        return old[b.count]
    }
}
