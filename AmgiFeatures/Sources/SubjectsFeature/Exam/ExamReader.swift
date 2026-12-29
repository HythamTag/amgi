//
//  ExamReader.swift
//  SubjectsFeature
//

import Foundation

/// The exercises of a sheet, with what it says about points and time.
struct ExamOutline: Codable, Equatable, Sendable {
    struct Exercise: Codable, Equatable, Sendable {
        var title: String
        /// Counted from zero.
        var page: Int
        /// `nil` when the sheet says nothing.
        var points: Double?
    }

    var exercises: [Exercise] = []
    var minutes: Int?
    /// What the sheet itself says about all points together.
    var total: Double?

    var points: Double { exercises.reduce(0) { $0 + ($1.points ?? 0) } }
    /// Some exercises are missing, or their points were read wrongly.
    var isIncomplete: Bool { total.map { abs($0 - points) > 0.01 } ?? false }

    /// Where the exercises of another paper of the same exam are on this one.
    /// The papers often name them a little differently: "Exercise 2: External
    /// Sensors", and then "Exercise 2: External Sensing", or only "Exercise 2".
    func pages(of titles: [String]) -> [String: Int] {
        let numbers = Dictionary(exercises.compactMap { one in Self.number(one.title).map { ($0, one.page) } }, uniquingKeysWith: { first, _ in first })
        var pages: [String: Int] = [:]
        for (place, title) in titles.enumerated() {
            pages[title] = exercises.first { $0.title == title }?.page ?? Self.number(title).flatMap { numbers[$0] }
                ?? (titles.count == exercises.count ? exercises[place].page : nil)
        }
        return pages
    }

    /// "Exercise 2: Sensors" is the second one.
    private static func number(_ title: String) -> Int? {
        title.prefix { $0 != ":" }.split { !$0.isNumber }.last.flatMap { Int($0) }
    }
}

/// Reads an exam or a worksheet from the text of its pages. What it can't find
/// people can put in themselves, so it leaves out what it is not sure of.
enum ExamReader {
    static func read(_ pages: [String]) -> ExamOutline {
        let lines = lines(of: pages), total = total(pages.prefix(2)), headings = headings(in: lines, total: total)
        var outline = ExamOutline(minutes: minutes(pages.prefix(2)), total: total)
        for (place, heading) in headings.enumerated() {
            let end = place + 1 < headings.count ? headings[place + 1].line : lines.count
            outline.exercises.append(.init(
                title: heading.title, page: lines[heading.line].page, points: heading.points ?? partPoints(lines[(heading.line + 1)..<end])
            ))
        }
        return outline
    }

    // MARK: Lines

    private struct Line {
        let text: String
        let page: Int
    }

    private static func lines(of pages: [String]) -> [Line] {
        pages.enumerated().flatMap { page, text in
            // Some PDFs put the head of the sheet and the first question in one line.
            text.replacing(/(?i)(\d\s*(?:points?|pts?|marks?|punkte?|minutes?|minuten))\s*((?:question|exercise|problem|task|aufgabe|frage|übung)\s+\d{1,2}\s*[(\[]\s*\d)/) { "\($0.1)\n\($0.2)" }
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { Line(text: $0, page: page) }
        }
    }

    // MARK: Exercises

    private struct Heading {
        /// "question", or empty for a bare number.
        let kind: String
        let number: Int
        let line: Int
        let title: String
        var points: Double?
    }

    private static func headings(in lines: [Line], total: Double?) -> [Heading] {
        let named = /(?i)^(question|exercise|problem|task|aufgabe|frage|übung|part|teil|section|q)\s*\.?\s*(\d{1,2}|[ivx]{1,4}|[a-h])\b(.*)$/
        let numbered = /^(\d{1,2})\s*[.):]\s*(.*)$/
        let titled = /(?i)^([^(\[]{3,70})[(\[]\s*\d{1,3}(?:[.,]\d{1,2})?\s*(?:points?|pts?|marks?|punkte?)\.?\s*[)\]]\s*[:.]?$/
        var found: [Heading] = []
        for (place, line) in lines.enumerated() where line.text.count < 200 {
            if let match = line.text.wholeMatch(of: named), let number = number(String(match.2)) {
                let rest = String(match.3)
                let points = points(in: rest) ?? pointsBelow(place, in: lines)
                // "Question 3 asks" is a sentence and no heading.
                guard points != nil || isHeading(rest) else { continue }
                let kind = String(match.1), name = kind.prefix(1).uppercased() + kind.dropFirst().lowercased()
                found.append(Heading(
                    kind: kind.lowercased(), number: number, line: place, title: title("\(name) \(match.2.uppercased())", rest), points: points
                ))
            } else if let match = line.text.wholeMatch(of: numbered), let number = Int(match.1) {
                let rest = String(match.2)
                // A list has numbers too, but no points.
                guard let points = points(in: rest) else { continue }
                found.append(Heading(kind: "", number: number, line: place, title: title("\(number)", rest), points: points))
            } else if line.text.first?.isUppercase == true, let match = line.text.wholeMatch(of: titled), let points = points(in: line.text) {
                let words = match.1.trimmingCharacters(in: CharacterSet(charactersIn: " .:,;–—-"))
                found.append(Heading(kind: titledKind, number: 0, line: place, title: words, points: points))
            }
        }
        return best(found, lines, total: total)
    }

    private static func isHeading(_ rest: String) -> Bool {
        guard let first = rest.trimmingCharacters(in: CharacterSet(charactersIn: " .:)–—-")).first else { return true }
        return rest.count < 90 && (first.isUppercase || first == "(" || first == "[")
    }

    private static func title(_ name: String, _ rest: String) -> String {
        let words = rest.replacing(/[(\[][^)\]]*[)\]]|\d+([.,]\d+)?\s*(?i:points?|pts?|marks?|punkte?)\b\.?/, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " .:,;)–—-_/|"))
        guard words.count > 2, words.contains(where: \.isLetter) else { return name }
        return "\(name): \(words.count > 60 ? words.prefix(58).trimmingCharacters(in: .whitespaces) + "…" : words)"
    }

    /// "Decision Trees [14 pts]", without a number.
    private static let titledKind = "titled"

    /// One kind of heading, each number once, in their order. The parts of an
    /// exercise can look like exercises too, but together they have fewer
    /// points.
    private static func best(_ all: [Heading], _ lines: [Line], total: Double?) -> [Heading] {
        func points(_ headings: [Heading]) -> Double {
            headings.enumerated().reduce(0) { sum, one in
                let end = one.offset + 1 < headings.count ? headings[one.offset + 1].line : lines.count
                return sum + (one.element.points ?? partPoints(lines[(one.element.line + 1)..<end]) ?? 0)
            }
        }
        var groups = Dictionary(grouping: all, by: \.kind)
            .map { (kind: $0.key, headings: $0.key == titledKind ? $0.value : sorted($0.value, lines)) }
            .filter { $0.headings.count > 1 || $0.headings.first?.points != nil }
            .map { (kind: $0.kind, headings: $0.headings, points: points($0.headings)) }
            // The one with more parts first, and the same one every time.
            .sorted { ($1.headings.count, $0.kind) < ($0.headings.count, $1.kind) }
        // A table on the first page can have another word than the exercises:
        // "Question 1: 10 out of 10 points".
        let tables = groups.filter { group in
            group.headings.allSatisfy { lines[$0.line].page == 0 } && groups.contains { other in
                other.headings.count == group.headings.count && other.headings.count > 1 && other.headings.allSatisfy { lines[$0.line].page > 0 }
            }
        }.map(\.kind)
        groups.removeAll { tables.contains($0.kind) }
        if let total {
            if let exact = groups.first(where: { abs($0.points - total) < 0.01 }) { return exact.headings }
            // "Multiple choice (30 points)", and then "Problem 1".
            if let titles = groups.first(where: { $0.kind == titledKind }) {
                for group in groups where group.kind != titledKind && abs(group.points + titles.points - total) < 0.01 {
                    return (group.headings + titles.headings).sorted { $0.line < $1.line }
                }
            }
        }
        // More than all points is a sign of parts that were counted twice. A
        // little more is only a mistake on the sheet.
        let fitting = groups.filter { group in total.map { group.points <= $0 * 1.05 } ?? true }
        return (fitting.isEmpty ? groups : fitting).max {
            ($0.points, $0.headings.count, $1.kind) < ($1.points, $1.headings.count, $0.kind)
        }?.headings ?? []
    }

    private static func sorted(_ all: [Heading], _ lines: [Line]) -> [Heading] {
        // The first page often has a table with all of them.
        let later = all.filter { lines[$0.line].page > 0 }, cover = all.filter { lines[$0.line].page == 0 }
        let isTable = cover.count > 1 && Set(cover.map(\.number)).isSubset(of: Set(later.map(\.number)))
        var result: [Heading] = []
        for heading in isTable ? later : all {
            guard let last = result.last else {
                result.append(heading)
                continue
            }
            if heading.number == last.number {
                // The same once more, on the next page or with its points.
                if last.points == nil { result[result.count - 1].points = heading.points }
            } else if heading.number > last.number, heading.number <= last.number + 3 {
                result.append(heading)
            }
        }
        if isTable {
            for place in result.indices where result[place].points == nil {
                result[place].points = cover.first { $0.number == result[place].number }?.points
            }
        }
        return result
    }

    private static func number(_ text: String) -> Int? {
        if let number = Int(text) { return number }
        let roman = ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii"]
        if let place = roman.firstIndex(of: text.lowercased()) { return place + 1 }
        guard text.count == 1, let letter = text.uppercased().unicodeScalars.first, ("A"..."H").contains(letter) else { return nil }
        return Int(letter.value) - 64
    }

    // MARK: Points

    /// "(6 points)", "[6 pts]", "6 Punkte", "(6P)".
    private static func points(in text: String) -> Double? {
        let named = /(?i)(\d{1,3}(?:[.,]\d{1,2})?)\s*-?\s*(?:points?|pts?|marks?|punkte?|pkte?)\b/
        let short = /[(\[]\s*(\d{1,3}(?:[.,]\d{1,2})?)\s*[Pp]\.?\s*[)\]]/
        guard let digits = text.firstMatch(of: named)?.1 ?? text.firstMatch(of: short)?.1 else { return nil }
        return Double(digits.replacing(",", with: ".")).flatMap { (0.25...200).contains($0) ? $0 : nil }
    }

    /// Some sheets have the points below the heading or at the edge.
    private static func pointsBelow(_ place: Int, in lines: [Line]) -> Double? {
        for line in lines[(place + 1)...].prefix(2) where line.text.count < 24 {
            if let points = points(in: line.text) { return points }
        }
        return nil
    }

    /// Of the parts of an exercise without points of its own.
    private static func partPoints(_ lines: ArraySlice<Line>) -> Double? {
        let part = /(?i)[(\[]\s*(\d{1,3}(?:[.,]\d{1,2})?)\s*(?:points?|pts?|marks?|punkte?|pkte?|p)\.?\s*[)\]]/
        let all = lines.flatMap { line in line.text.matches(of: part).compactMap { Double($0.1.replacing(",", with: ".")) } }
        return all.isEmpty ? nil : all.reduce(0, +)
    }

    /// "a total of 120 points", "Total: 60 marks", "100 points in total".
    private static func total(_ pages: ArraySlice<String>) -> Double? {
        let before = /(?i)total\b\s*(?:number\s+)?(?:of\s+)?(?:points|marks|punkte)?\s*(?:is|are|:|=|available)?\s*(\d{2,3})\s*(?:points|marks|pts|punkte)?\b/
        let after = /(?i)\b(\d{2,3})\s*(?:points|marks|pts|punkte)\s*(?:in\s+)?(?:total|insgesamt|gesamt)\b/
        let outOf = /(?i)\bout\s+of\s+(\d{2,3})\s*(?:points|marks)\b/
        let text = pages.joined(separator: "\n")
        // Parts have totals of their own.
        let found = text.matches(of: before).map(\.1) + text.matches(of: after).map(\.1) + text.matches(of: outOf).map(\.1)
        return found.compactMap { Double($0) }.max()
    }

    // MARK: Time

    /// "90 minutes", "2 hours", "1 hour 30 min".
    private static func minutes(_ pages: ArraySlice<String>) -> Int? {
        let text = pages.joined(separator: "\n")
        let hours = /(?i)\b(\d(?:[.,]5)?|one|two|three|four)\s*-?\s*(?:hours?|hrs?|h|stunden?)\b(?:\s*(?:and|und|,)?\s*(\d{2})\s*(?:minutes|min))?/
        let minutes = /(?i)\b(\d{2,3})\s*-?\s*(?:minutes?|mins?|minuten)\b/
        let words = ["one": 1.0, "two": 2, "three": 3, "four": 4]
        if let match = text.firstMatch(of: hours), let count = words[match.1.lowercased()] ?? Double(match.1.replacing(",", with: ".")) {
            let all = Int(count * 60) + (match.2.flatMap { Int($0) } ?? 0)
            if (20...360).contains(all) { return all }
        }
        guard let found = text.firstMatch(of: minutes).flatMap({ Int($0.1) }) else { return nil }
        return (10...360).contains(found) ? found : nil
    }
}
