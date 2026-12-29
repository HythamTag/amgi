//
//  LectureKin.swift
//  SubjectsFeature
//

import AnkiKit
import Foundation

/// What belongs to a lecture, by its name: the deck and the worksheets.
/// “06 - Offpolicy Actor Critic” and “Lecture 06 - Off-Policy Actor-Critic” are
/// the same one.
struct LectureKin: Sendable {
    private let number: LectureNumber?
    private let words: Set<String>

    /// What a sheet is, not what it is about.
    private static let kinds: Set<String> = ["question", "answer", "solution", "worksheet", "exercise", "sheet", "note"]

    init(_ name: String) {
        number = LectureNumber(name: name).map { LectureNumber($0.number, letter: $0.letter) }
        let topic = LectureVideos.topicWords(name).map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : $0 }
        words = Set(topic).subtracting(Self.kinds)
    }

    /// - Parameter isLoose: a number alone is enough, as in “Lecture 4”.
    func fits(_ name: String, isLoose: Bool = false) -> Bool {
        let other = LectureKin(name)
        guard let number, let otherNumber = other.number else { return !words.isEmpty && words == other.words }
        guard number == otherNumber else { return false }
        guard !words.isEmpty, !other.words.isEmpty else { return isLoose || words.isEmpty == other.words.isEmpty }
        return !words.isDisjoint(with: other.words)
    }

    /// The deck of the lecture, the one nearest to the top. Deeper ones have
    /// numbers for other reasons: “04 - Problems”.
    func deck(in folder: DeckTreeNode?) -> DeckTreeNode? {
        var level = folder?.children ?? [], isTop = true
        while !level.isEmpty {
            if let found = level.first(where: { fits($0.name) }) ?? (isTop ? level.first { fits($0.name, isLoose: true) } : nil) { return found }
            level = level.flatMap(\.children)
            isTop = false
        }
        return nil
    }
}
