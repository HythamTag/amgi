//
//  LectureOutline.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// What the slides of a lecture are about, in their order: the start of a map.
struct LectureOutline: Equatable, Sendable {
    /// One line of text on a slide, with its place seen from the upper left.
    struct Line: Equatable, Sendable {
        var text: String
        var rect: CGRect
    }

    /// Slides in a row with the same title.
    struct Topic: Equatable, Sendable {
        var title: String
        /// Counted from zero.
        var pages: [Int]
        var below: [Topic] = []

        /// Also those of all topics below it.
        var allPages: [Int] { pages + below.flatMap(\.allPages) }
    }

    /// A line of the contents that a PDF can bring along.
    struct Entry: Equatable, Sendable {
        var title: String
        var page: Int
        /// Zero for the highest.
        var level: Int
    }

    var topics: [Topic] = []

    var count: Int {
        func count(_ topics: [Topic]) -> Int { topics.reduce(0) { $0 + 1 + count($1.below) } }
        return count(topics)
    }

    /// Of slides.
    /// - Parameters:
    ///   - titles: one for each slide, `nil` for a slide that has none.
    ///   - contents: of the PDF itself. With them the topics have sections, or
    ///     better titles.
    init(titles: [String?], contents: [Entry] = []) {
        let highest = contents.map(\.level).min() ?? 0
        var topics = Self.topics(Self.better(titles, contents))
        // The first slide mostly shows only the name of the lecture.
        if let first = topics.first, first.pages == [0], topics.count > 1 { topics.removeFirst() }
        topics.removeAll { Self.isAgenda($0.title) }
        let sections = contents.filter { $0.level == highest }
        // Fewer than three sections say no more than the titles do, and a name
        // for every slide is no section.
        guard Set(sections.map(\.page)).count > 2, sections.count * 2 <= topics.count else {
            self.topics = topics
            return
        }
        self.topics = topics.compactMap { $0.between(0, sections[0].page) }
        for (number, section) in sections.enumerated() {
            let end = sections.dropFirst(number + 1).first { $0.page > section.page }?.page ?? .max
            let own = section.page < end ? topics.compactMap { $0.between(section.page, end) } : []
            let title = Self.clean(section.title)
            if title.isEmpty || Self.nameless.contains(Self.key(title)) {
                self.topics += own
                continue
            }
            // A slide with only the name of its section is no topic of its own.
            let below = own.filter { Self.key($0.title) != Self.key(title) }
            let pages = own.filter { Self.key($0.title) == Self.key(title) }.flatMap(\.pages)
            self.topics.append(Topic(title: title, pages: pages.isEmpty && below.isEmpty ? [section.page] : pages, below: below))
        }
    }

    /// Of a script or a book: its chapters, and what is in them.
    init(chapters: [Entry]) {
        let highest = chapters.map(\.level).min() ?? 0
        for entry in chapters where entry.level <= highest + 1 {
            let topic = Topic(title: Self.clean(entry.title), pages: [entry.page])
            guard !topic.title.isEmpty else { continue }
            if entry.level > highest, !topics.isEmpty { topics[topics.count - 1].below.append(topic) } else { topics.append(topic) }
        }
    }

    /// Presentation apps name every slide in the PDF. That is more exact than
    /// what can be seen on it.
    private static func better(_ titles: [String?], _ contents: [Entry]) -> [String?] {
        // The deepest one is the slide, the others are its section.
        let deepest = Dictionary(contents.map { ($0.page, $0) }) { $0.level >= $1.level ? $0 : $1 }
        guard deepest.count * 5 >= titles.count * 4 else { return titles }
        return titles.enumerated().map { page, title in deepest[page].map { clean($0.title) }.flatMap { $0.isEmpty ? nil : $0 } ?? title }
    }

    /// What presentation apps call the first section when nobody named it.
    private static let nameless: Set<String> = ["default section", "standardabschnitt", "untitled section", "abschnitt ohne titel"]

    /// It only says what comes next.
    private static func isAgenda(_ title: String) -> Bool {
        let first = key(title).split(separator: " ").first.map(String.init) ?? ""
        return ["agenda", "outline", "contents", "gliederung", "inhalt", "inhaltsverzeichnis"].contains(first) || key(title) == "table of contents"
    }

    private static func topics(_ titles: [String?]) -> [Topic] {
        var topics: [Topic] = []
        for (page, title) in titles.enumerated() {
            let title = title.map(clean) ?? ""
            // "Bellman Equation (2)" goes on with "Bellman Equation".
            if let last = topics.last, title.isEmpty || key(title) == key(last.title) {
                topics[topics.count - 1].pages.append(page)
            } else if !title.isEmpty {
                topics.append(Topic(title: title, pages: [page]))
            }
        }
        return topics
    }

    // MARK: Titles

    /// The largest words in the upper part of a slide.
    static func title(of lines: [Line], in size: CGSize) -> String? {
        let upper = lines.filter { line in
            line.rect.minY < size.height * 0.3 && line.rect.height > 1 && isWords(line.text)
        }
        guard let tallest = upper.map(\.rect.height).max() else { return nil }
        let large = upper.filter { $0.rect.height > tallest * 0.86 }.sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
        guard let first = large.first else { return nil }
        var title = first.text, last = first.rect
        for line in large.dropFirst() where title.count < 90 {
            let isNext = line.rect.minY - last.maxY < last.height * 0.7 && line.rect.minY > last.minY + last.height * 0.5
            let isBeside = abs(line.rect.midY - last.midY) < last.height * 0.4
            // The second line of a title starts below its first one.
            guard isBeside || (isNext && abs(line.rect.minX - first.rect.minX) < size.width * 0.12) else { continue }
            title += " " + line.text
            last = line.rect
        }
        return clean(title)
    }

    /// The pieces of a formula are none.
    private static func isWords(_ text: String) -> Bool {
        let signs = text.filter { !$0.isWhitespace }
        return signs.count { $0.isLetter } * 10 >= signs.count * 6 && text.split { !$0.isLetter }.contains { $0.count > 2 }
    }

    /// "Slide 12: Baselines" is only "Baselines", and "Folie 12" is nothing.
    private static func withoutNumber(_ title: String) -> String {
        let words = title.split(maxSplits: 2, whereSeparator: \.isWhitespace)
        guard words.count > 1, ["slide", "folie"].contains(words[0].lowercased()) else { return title }
        let number = words[1].hasSuffix(":") ? words[1].dropLast() : words[1]
        guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return title }
        return words.count > 2 ? String(words[2]) : ""
    }

    static func clean(_ title: String) -> String {
        var words = withoutNumber(title).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let last = words.last, ":–-·•".contains(last) || last.isWhitespace { words.removeLast() }
        guard words.count > 110 else { return words }
        return words.prefix(110).split(separator: " ").dropLast().joined(separator: " ") + " …"
    }

    /// Without "(2)", "(I)", "II", "cont." or "2/3" at its end.
    private static func key(_ title: String) -> String {
        var title = title.lowercased()
        if title.hasSuffix(")"), let open = title.lastIndex(of: "("), ["(i)", "(v)", "(vi)", "(vii)"].contains(title[open...]) {
            title = String(title[..<open])
        }
        var words = title.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let signs: Set<String> = ["ii", "iii", "iv", "cont", "contd", "continued", "ctd"]
        while words.count > 1, let last = words.last, signs.contains(last) || last.allSatisfy(\.isNumber) { words.removeLast() }
        return words.joined(separator: " ")
    }
}

private extension LectureOutline.Topic {
    /// Only its slides from one up to another.
    func between(_ start: Int, _ end: Int) -> LectureOutline.Topic? {
        let inside = pages.filter { $0 >= start && $0 < end }
        return inside.isEmpty ? nil : LectureOutline.Topic(title: title, pages: inside)
    }
}
