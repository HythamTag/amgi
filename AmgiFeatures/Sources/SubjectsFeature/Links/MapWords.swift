//
//  MapWords.swift
//  SubjectsFeature
//

import Foundation

/// Finds the names of boxes in the words of a slide.
struct MapWords: Sendable {
    struct Hit: Equatable, Sendable {
        /// Which of the names.
        var name: Int
        /// As `PDFPage` counts.
        var range: NSRange
    }

    private struct Word: Equatable, Sendable {
        var simple: String
        /// "TD" is a name, "td" is not.
        var capitals: String?
        var range = NSRange()
        /// Nothing but a space or a hyphen before it.
        var isBound = false
    }

    private struct Name: Sendable {
        var number: Int
        var words: [Word]
    }

    /// By their first word, the long ones first.
    private var names: [String: [Name]] = [:]

    var isEmpty: Bool { names.isEmpty }

    init(_ titles: [String]) {
        for (number, title) in titles.enumerated() {
            for words in Self.ways(to: title) {
                guard let first = words.first else { continue }
                names[first.simple, default: []].append(Name(number: number, words: words))
            }
        }
        for key in names.keys { names[key]?.sort { ($0.words.count, $1.number) > ($1.words.count, $0.number) } }
    }

    /// How many of the texts have each name.
    func spread(in texts: [String]) -> [Int: Int] {
        texts.reduce(into: [:]) { all, text in for hit in hits(in: text) { all[hit.name, default: 0] += 1 } }
    }

    /// The first place of every name, none of them inside another one.
    func hits(in text: String) -> [Hit] {
        guard !names.isEmpty else { return [] }
        let words = Self.words(in: text)
        var hits: [Hit] = [], place = 0
        while place < words.count {
            guard let name = names[words[place].simple]?.first(where: { Self.fits($0.words, words, at: place) }) else {
                place += 1
                continue
            }
            let first = words[place].range, last = words[place + name.words.count - 1].range
            if !hits.contains(where: { $0.name == name.number }) {
                hits.append(Hit(name: name.number, range: NSRange(location: first.location, length: NSMaxRange(last) - first.location)))
            }
            place += name.words.count
        }
        return hits
    }

    private static func fits(_ name: [Word], _ words: [Word], at place: Int) -> Bool {
        guard place + name.count <= words.count else { return false }
        for (number, wanted) in name.enumerated() {
            let word = words[place + number]
            guard word.simple == wanted.simple, number == 0 || word.isBound else { return false }
            if let capitals = wanted.capitals, word.capitals != capitals { return false }
        }
        return true
    }

    // MARK: Names

    /// "Markov Decision Process (MDP)" is known by both. Nothing for a name
    /// that could mean anything.
    private static func ways(to title: String) -> [[Word]] {
        var title = title
        // "3.2 Value Iteration", "Chapter 8: Mapping"
        if let number = title.firstMatch(of: /^\s*((?i:chapter|lecture|part|section)\s*)?\d+(\.\d+)*\s*[.):–-]?\s+(?=\S)/) { title.removeSubrange(number.range) }
        var ways = [title]
        if let inner = title.firstMatch(of: /\(([^()]+)\)/) {
            var outer = title
            outer.removeSubrange(inner.range)
            // Not for "(II)" or "(capacitive)".
            let short = String(inner.1), isShort = Self.words(in: short).count == 1 && Self.words(in: short)[0].capitals != nil
            ways = isShort && short.contains { !"IVX".contains($0) } ? [outer, short] : [outer]
        }
        return ways.compactMap { way in
            var words = words(in: way)
            while let first = words.first, ["the", "a", "an"].contains(first.simple) { words.removeFirst() }
            guard (1...6).contains(words.count), !tooCommon.contains(words.map(\.simple).joined(separator: " ")) else { return nil }
            guard words.contains(where: { !small.contains($0.simple) && !$0.simple.allSatisfy(\.isNumber) }) else { return nil }
            if words.count == 1, words[0].capitals == nil, words[0].range.length < 4 { return nil }
            // In "TD Learning" the other word says enough.
            if words.count > 1 { for number in words.indices { words[number].capitals = nil } }
            return words
        }
    }

    /// Nearly every lecture has a slide with one of these names.
    private static let tooCommon: Set<String> = [
        "motivation", "introduction", "summary", "overview", "outline", "agenda", "recap", "repetition", "example", "question", "content",
        "table of content", "conclusion", "discussion", "reference", "literature", "exercise", "homework", "solution", "note", "remark", "idea",
        "key idea", "main idea", "problem", "problem statement", "definition", "theorem", "proof", "goal", "today", "last time", "next time",
        "method", "approach", "result", "application", "lecture", "chapter", "part", "thank you", "organization", "learning goal", "takeaway",
        "example 1", "example 2", "more example", "pro and con", "advantage", "disadvantage", "limitation", "property", "basic", "background",
        "related work", "what is next", "in general", "general", "notation", "new", "other", "step", "topic", "video", "demo", "slide", "page",
    ]

    private static let small: Set<String> = [
        "the", "a", "an", "of", "and", "or", "in", "on", "for", "to", "with", "is", "are", "vs", "by", "as", "at", "from", "it", "we", "how", "what", "why",
    ]

    // MARK: Words

    private static func words(in text: String) -> [Word] {
        var words: [Word] = [], word = "", start = 0, place = 0, isBound = false
        func end() {
            guard !word.isEmpty else { return }
            let isShort = word.count <= 6 && word.first?.isUppercase == true && word.count(where: \.isUppercase) >= 2
            words.append(Word(
                simple: simple(word), capitals: isShort ? capitals(word) : nil, range: NSRange(location: start, length: place - start), isBound: isBound
            ))
            word = ""
            isBound = true
        }
        for sign in text {
            if sign.isLetter || sign.isNumber {
                if word.isEmpty { start = place }
                word.append(sign)
            } else {
                end()
                if !sign.isWhitespace, sign != "-", sign != "\u{2010}", sign != "\u{2011}", sign != "–" { isBound = false }
            }
            place += sign.utf16.count
        }
        end()
        return words
    }

    /// "MDPs" are more than one MDP.
    private static func capitals(_ word: String) -> String { word.hasSuffix("s") ? String(word.dropLast()) : word }

    /// "Policies" and "policy" are the same word.
    private static func simple(_ word: String) -> String {
        var word = word.lowercased()
        // "ﬁ" as one sign, as some PDFs have it.
        if word.unicodeScalars.contains(where: { (0xFB00...0xFB06).contains($0.value) }) { word = word.decomposedStringWithCompatibilityMapping }
        if word.count > 4, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        if word.count > 5, ["ses", "xes", "zes", "ches", "shes"].contains(where: word.hasSuffix) { return String(word.dropLast(2)) }
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") && !word.hasSuffix("is") && !word.hasSuffix("us") ? String(word.dropLast()) : word
    }
}
