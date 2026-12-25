//
//  SlideMention.swift
//  SubjectsFeature
//

import AnkiKit
import Foundation

/// The number of a lecture or an exercise, as names of files, decks and tags
/// have it: "05 - Policy Gradient", "Lecture_05", "Chapter-03a", "Tutorial 3".
struct LectureNumber: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case lecture, exercise }

    var kind: Kind
    var number: Int
    /// "a" in "Lecture 03a". Mostly empty.
    var letter = ""

    init(kind: Kind = .lecture, _ number: Int, letter: String = "") {
        self.kind = kind
        self.number = number
        self.letter = letter
    }

    init?(name: String) {
        if let found = Self.named?.groups(in: name).first {
            self.init(word: found[1], number: found[2], letter: found[3])
        } else if let found = Self.leading?.groups(in: name).first {
            self.init(word: Self.isExercise(name) ? "exercise" : "lecture", number: found[1], letter: found[2])
        } else {
            return nil
        }
    }

    /// A tag has a number at its start for other reasons: "01_Flashcards".
    init?(tag: String) {
        guard let found = Self.named?.groups(in: tag).first else { return nil }
        self.init(word: found[1], number: found[2], letter: found[3])
    }

    fileprivate init?(word: String, number: String, letter: String) {
        guard let number = Int(number) else { return nil }
        self.init(kind: Self.isExercise(word) ? .exercise : .lecture, number, letter: letter.lowercased())
    }

    fileprivate static let lectures = "lecture|lec|chapter|kapitel|vorlesung|vl|week|woche|unit|session"
    fileprivate static let exercises = "tutorial|exercise|übung|uebung|sheet|blatt|worksheet|assignment|homework|solutions?|lösung|loesung|questions?|quiz"

    /// A number that stands behind one of these words.
    private static let named = try? NSRegularExpression(
        pattern: "(?i)(?<![a-zäöüß])(\(lectures)|\(exercises))[\\s_\\-]*0*(\\d{1,2})([a-z]?)(?![a-z0-9])"
    )
    /// The number at the start: that is how most lecture files are called.
    private static let leading = try? NSRegularExpression(pattern: "(?i)^\\s*0*(\\d{1,2})([a-z]?)(?![a-z0-9.])")
    private static let exerciseWord = try? NSRegularExpression(pattern: "(?i)(?<![a-zäöüß])(\(exercises)|solution|exam|klausur)(?![a-zäöüß])")

    private static func isExercise(_ text: String) -> Bool { exerciseWord?.groups(in: text).isEmpty == false }
}

/// "Source: Lecture 02, pages 30 and 32" in the text of a card.
struct SlideMention: Equatable, Sendable {
    var lecture: LectureNumber
    /// Counted from zero, the first one named comes first.
    var pages: [Int]

    /// - Parameter text: without HTML.
    static func all(in text: String) -> [SlideMention] {
        (regex?.groups(in: text) ?? []).compactMap { found in
            guard let lecture = LectureNumber(word: found[1], number: found[2], letter: found[3]),
                  let first = Int(found[5]), first > 0 else { return nil }
            var pages = [first]
            for more in moreRegex?.groups(in: found[6]) ?? [] {
                guard let next = Int(more[2]), let last = pages.last else { continue }
                if ["-", "–", "to", "bis"].contains(more[1].lowercased()) {
                    if next > last { pages += (last + 1)...min(next, last + longestRange) }
                } else if next > 0, !pages.contains(next) {
                    pages.append(next)
                }
            }
            return SlideMention(lecture: lecture, pages: pages.map { $0 - 1 })
        }
    }

    /// "Pages 1 to 90" says nothing about one card.
    private static let longestRange = 12

    /// Between the lecture and the page there may be a name in brackets or a
    /// few words, but no other number and no new sentence: "Lecture 5. See
    /// Bishop, page 300" does not mean a slide.
    private static let regex = try? NSRegularExpression(
        pattern: "(?i)\\b(\(LectureNumber.lectures)|\(LectureNumber.exercises))\\.?[\\s_\\-]*0*(\\d{1,2})([a-z]?)\\b"
            + "((?:\\s*\\([^)]{0,80}\\))?[^\\d.;]{0,60}?)\\b(?:pdf\\s+)?"
            + "(?:slides?|pages?|folien?|seiten?|pp?\\.)\\s*(?:pp?\\.\\s*)?p?0*(\\d{1,3})\\b"
            + "((?:\\s*(?:[-–,]|and|und|&|to|bis)\\s*p?0*\\d{1,3}\\b)*)"
    )
    private static let moreRegex = try? NSRegularExpression(pattern: "(?i)\\s*([-–,]|and|und|&|to|bis)\\s*p?0*(\\d{1,3})\\b")
}

extension NSRegularExpression {
    /// Every match with its groups; one that is not there is empty.
    func groups(in text: String) -> [[String]] {
        let whole = text as NSString
        return matches(in: text, range: NSRange(location: 0, length: whole.length)).map { match in
            (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : whole.substring(with: match.range(at: $0)) }
        }
    }
}
