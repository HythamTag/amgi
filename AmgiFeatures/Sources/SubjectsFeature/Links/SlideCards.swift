//
//  SlideCards.swift
//  SubjectsFeature
//

import AnkiKit
import Foundation
import Theme

/// A card as far as its slide is concerned.
struct SlideCard: Identifiable, Equatable, Sendable {
    let id: NoteID
    let question: String
    let answer: String
    /// The question as the card has it.
    private let front: String
    /// What its deck or its tags say.
    let lecture: LectureNumber?
    /// What it says itself, mostly in its last line.
    let mentions: [SlideMention]

    /// For the eye. The words to search with have their formulas as they are.
    var shownQuestion: String {
        let line = AnkiKit.CardText.line(front)
        return line.isEmpty ? L("Picture or Sound Only") : line
    }

    init(_ note: NoteRecord, lecture ofDeck: LectureNumber?) {
        id = note.id
        let sides = note.flds.split(separator: "\u{1f}", omittingEmptySubsequences: false)
        let texts = sides.map(Self.line)
        mentions = texts.reversed().flatMap(SlideMention.all)
        lecture = ofDeck ?? note.tags.split(separator: " ").lazy.compactMap { LectureNumber(tag: String($0)) }.first
        let words = texts.map(Self.withoutSource)
        let first = AnkiKit.CardText.questionField(of: sides, first: words.firstIndex { !$0.isEmpty } ?? 0)
        question = words.indices.contains(first) ? words[first] : ""
        front = sides.indices.contains(first) ? String(sides[first]) : ""
        answer = words.dropFirst(first + 1).joined(separator: " ")
    }

    private static func line(_ html: Substring) -> String {
        AnkiKit.CardText.plainTextForTTS(String(html)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let source = try? NSRegularExpression(pattern: "(?i)\\b(source|quelle):.*$")

    /// "Source: Lecture 2" is not what the card is about.
    private static func withoutSource(_ text: String) -> String {
        guard let source else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return source.stringByReplacingMatches(in: text, range: range, withTemplate: "").trimmingCharacters(in: .whitespaces)
    }
}

/// Which document of a folder belongs to which lecture.
struct LectureFiles: Sendable {
    private let files: [LectureNumber: SubjectFile]

    init(_ documents: [SubjectFile]) {
        let numbered = documents.compactMap { file in Self.number(of: file).map { ($0, file) } }
        files = Dictionary(grouping: numbered, by: \.0).compactMapValues { same in
            // "05 Policy Gradient" and not "05 Policy Gradient, solutions".
            same.map(\.1).min { Self.rank($0) < Self.rank($1) }
        }
    }

    subscript(number: LectureNumber) -> SubjectFile? { files[number] }

    /// `nil` also when another document is the main one of this lecture.
    func number(of file: SubjectFile) -> LectureNumber? { files.first { $0.value.id == file.id }?.key }

    /// The name of the file says it, or else the folder it is in.
    private static func number(of file: SubjectFile) -> LectureNumber? {
        LectureNumber(name: file.name)
            ?? file.folder.components(separatedBy: "/").reversed().lazy.compactMap { LectureNumber(name: $0) }.first
    }

    /// The smallest one is the lecture itself: no addition to it, its number in
    /// its own name, and a short name.
    private static func rank(_ file: SubjectFile) -> (Int, Int, Int, String) {
        let isAddition = ["solution", "lösung", "exam", "klausur", "notes", "script", "skript", "transcript", "handout", "summary"]
            .contains(where: file.name.localizedCaseInsensitiveContains)
        return (isAddition ? 1 : 0, LectureNumber(name: file.name) == nil ? 1 : 0, file.name.count, file.id)
    }
}

/// The cards of one document, sorted by its pages.
struct SortedCards: Equatable, Sendable {
    /// By page, counted from zero.
    var pages: [Int: [NoteID]] = [:]
    /// Cards of this lecture that belong to no page yet.
    var open: [SlideCard] = []

    /// - Parameters:
    ///   - pageCount: a card can name a page of an older version.
    ///   - identity: of the document, see `DocumentModel.identity`.
    ///   - own: the pages of a notebook, or own ones in a PDF.
    init(
        _ cards: [SlideCard], of file: SubjectFile, in subject: Subject.ID, identity: UUID?, pageCount: Int, isNotebook: Bool = false,
        own sheets: [UUID: Int] = [:], lectures: LectureFiles, choices: [NoteID: CardLinks.Choice]
    ) {
        let own = lectures.number(of: file)
        for card in cards {
            switch choices[card.id] {
            case .noSlide: continue
            case .slide(let source):
                let isHere = source.document.map { $0 == identity } ?? (source.subject == subject && source.file == file.id)
                guard isHere else { continue }
                let page = source.sheet.map { sheets[$0] } ?? (source.page < pageCount ? source.page : nil)
                if let page { pages[page, default: []].append(card.id) }
            case nil:
                guard !isNotebook else { continue }
                let named = card.mentions.filter { lectures[$0.lecture] != nil }
                guard named.isEmpty else {
                    let here = named.filter { $0.lecture == own }.flatMap(\.pages).filter { $0 < pageCount }
                    for page in Set(here) { pages[page, default: []].append(card.id) }
                    continue
                }
                if let own, card.lecture == own { open.append(card) }
            }
        }
        pages = pages.mapValues { $0.sorted { $0.rawValue < $1.rawValue } }
    }
}
