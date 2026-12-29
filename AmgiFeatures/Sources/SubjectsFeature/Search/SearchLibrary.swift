//
//  SearchLibrary.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme

/// One document or notebook with all its words, as far as they are known.
struct SearchDocument: Identifiable, Sendable {
    let subject: Subject
    let file: SubjectFile
    let writing: WritingFolder
    let isExam: Bool
    let name: SearchText
    /// By page.
    var printed: [SearchText] = []
    /// Typed words, boxes of a map and names of derivations.
    var typed: [Own] = []
    var ink: [Own] = []
    var videos: [Spoken] = []
    /// What the own pages of a PDF are called.
    var ownPages: [Int: String] = [:]

    var id: String { subject.id + "/" + file.id }

    /// Something of someone's own.
    struct Own: Sendable {
        /// What it says, and for handwriting what it could say too.
        let texts: [SearchText]
        let page: Int
        var rect: CGRect?
        var box: UUID?
        var derivation: UUID?
        /// For a picture of it.
        var key: InkKey?
        /// Shown instead of its text, that nobody wants to read.
        var label: String?
    }

    struct Spoken: Sendable {
        struct Line: Sendable {
            let text: SearchText
            let time: Double
        }

        let video: String
        let lines: [Line]
    }
}

/// A place where the words are.
struct FoundPlace: Identifiable, Sendable {
    enum Kind: Hashable, Sendable { case file, page, exam, own, spoken }

    /// Where in the document.
    enum Spot: Hashable, Sendable {
        case start
        case page(Int)
        case own(page: Int, rect: CGRect?, box: UUID?, derivation: UUID?, key: InkKey?)
        case moment(video: String, time: Double)
    }

    let kind: Kind
    let document: SearchDocument.ID
    let subject: Subject
    let file: SubjectFile
    let spot: Spot
    /// A few words around it.
    let words: String
    let score: Double
    /// "3a" for an own page of a PDF.
    var ownPage: String?

    var id: [AnyHashable] { [kind, document, spot] }

    /// Counted from zero.
    var page: Int? {
        switch spot {
        case .page(let page), .own(let page, _, _, _, _): page
        case .start, .moment: nil
        }
    }

    var pageName: String? { ownPage ?? page.map { "\($0 + 1)" } }
}

struct FoundPlaces: Sendable {
    /// The best ones first.
    var places: [FoundPlace.Kind: [FoundPlace]] = [:]
    var counts: [FoundPlace.Kind: Int] = [:]
    /// Only when there is nothing: words that are there and look alike.
    var suggestion: String?

    /// Nobody looks at more.
    static let most = 200

    var count: Int { counts.values.reduce(0, +) }
}

extension [SearchDocument] {
    @concurrent
    func find(_ query: SearchQuery) async -> FoundPlaces {
        var found: [FoundPlace.Kind: [FoundPlace]] = [:]
        for one in self {
            guard !Task.isCancelled else { return FoundPlaces() }
            func add(_ kind: FoundPlace.Kind, _ spot: FoundPlace.Spot, _ words: String, _ score: Double) {
                var place = FoundPlace(kind: kind, document: one.id, subject: one.subject, file: one.file, spot: spot, words: words, score: score)
                place.ownPage = place.page.flatMap { one.ownPages[$0] }
                found[kind, default: []].append(place)
            }
            if let score = query.score(one.name) { add(.file, .start, "", score) }
            for (page, text) in one.printed.enumerated() {
                if let score = query.score(text) { add(one.isExam ? .exam : .page, .page(page), query.piece(of: text.shown), score) }
            }
            for own in one.typed + one.ink {
                guard let (text, score) = own.texts.lazy.compactMap({ text in query.score(text).map { (text, $0) } }).first else { continue }
                add(.own, .own(page: own.page, rect: own.rect, box: own.box, derivation: own.derivation, key: own.key), own.label ?? query.piece(of: text.shown), score)
            }
            for video in one.videos {
                for line in video.lines {
                    if let score = query.score(line.text) { add(.spoken, .moment(video: video.video, time: line.time), line.text.shown, score) }
                }
            }
        }
        var places = FoundPlaces(places: found.mapValues { Self.best($0) }, counts: found.mapValues(\.count))
        if found.isEmpty { places.suggestion = query.corrected(with: knownWords) }
        return places
    }

    private static func best(_ places: [FoundPlace]) -> [FoundPlace] {
        // In the order of the lecture where they fit equally well.
        let sorted = places.enumerated().sorted { ($0.element.score, $1.offset) > ($1.element.score, $0.offset) }
        return sorted.prefix(FoundPlaces.most).map { $0.element }
    }

    /// How often each word is there.
    private var knownWords: [String: Int] {
        reduce(into: [:]) { known, one in
            for text in [one.name] + one.printed + (one.typed + one.ink).compactMap(\.texts.first) {
                for word in text.words where word.count > 2 { known[String(word), default: 0] += 1 }
            }
        }
    }
}

// MARK: What there is

extension SubjectFiles {
    /// All documents of the folders with what is in their own files. The words
    /// of PDFs and of handwriting come later: that takes longer.
    @concurrent
    func searchDocuments(in subjects: [Subject]) async -> [SearchDocument] {
        subjects.flatMap { subject -> [SearchDocument] in
            let contents = contents(of: subject), exams = ExamSheets(contents.documents), sheets = Set(exams.sheets.map(\.id))
            return (contents.documents + contents.notebooks).map { file in
                let writing = writing(on: file, of: subject)
                var one = SearchDocument(
                    subject: subject, file: file, writing: writing, isExam: sheets.contains(file.id) || exams.showsAnswers(file),
                    name: SearchText(file.name)
                )
                let index = writing.loadIndex()
                one.typed = index.searchable
                one.ownPages = index.ownNames
                return one
            }
        }
    }
}

extension WritingIndex {
    /// Everything that is there as words already.
    var searchable: [SearchDocument.Own] {
        var all: [SearchDocument.Own] = items.compactMap { item in
            if case .formula(let tex, _) = item.content {
                return .init(texts: [SearchText(tex)], page: item.page, rect: item.rect, label: L("Formula"))
            }
            return item.text.map { .init(texts: [SearchText($0.plain)], page: item.page, rect: item.rect) }
        }
        all += derivations.filter { !$0.title.isEmpty }.map {
            .init(texts: [SearchText($0.title)], page: $0.page, rect: $0.rect, derivation: $0.id)
        }
        all += (map?.rows(all: true) ?? []).map { box, _ in
            .init(texts: [SearchText(([box.title] + box.parts.map(\.words) + [box.lineWords].compactMap(\.self)).joined(separator: " "))], page: 0, box: box.id)
        }
        return all.filter { !$0.texts[0].shown.isEmpty }
    }

    /// Where the lines of a file with ink are. `nil` for one that nothing
    /// shows any more.
    func own(_ texts: [String], at rect: CGRect, in file: String) -> SearchDocument.Own? {
        let texts = texts.map(SearchText.init)
        if let key = InkKey(fileName: file) {
            switch key {
            case .page(let page): return .init(texts: texts, page: page, rect: rect, key: key)
            case .sheet(let id):
                return page(ofSheet: id).map { .init(texts: texts, page: $0, rect: rect, key: key) }
            case .derivation(let id):
                if let one = derivations.first(where: { $0.id == id }) {
                    return .init(texts: texts, page: one.page, rect: rect, derivation: id, key: key)
                }
                return map?.box(ofDerivation: id).map { .init(texts: texts, page: 0, rect: rect, box: $0.id, derivation: id, key: key) }
            }
        }
        return map?.boxes.first { $0.files.contains(file) }.map { .init(texts: texts, page: 0, box: $0.id) }
    }
}
