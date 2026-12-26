//
//  SlideCardReader.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import PDFKit

/// Reads the cards of a folder's deck, away from the screen.
struct SlideCardReader: Sendable {
    @Dependency(\.noteClient) private var noteClient
    @Dependency(\.deckClient) private var deckClient

    /// - Parameter linked: cards that belong to a slide of the folder, but maybe
    ///   to another deck.
    func cards(of settings: SubjectSettings, linked: [NoteID] = []) async throws -> [SlideCard] {
        var notes: [NoteRecord] = []
        var lectures: [NoteID: LectureNumber] = [:]
        var whole: LectureNumber?
        let decks = try await deckClient.fetchAll().filter { !$0.isFiltered }
        if let root = Self.root(of: settings, in: decks) {
            for (deck, number) in Self.lectureDecks(decks.map(\.name), in: root.name) {
                for id in try await noteClient.searchIDs(DeckSearch.term(deck), .created) { lectures[id] = number }
            }
            notes = try await noteClient.searchAll(DeckSearch.term(root.name), nil)
            whole = LectureNumber(name: root.name.components(separatedBy: "::").last ?? root.name)
        }
        let elsewhere = Set(linked).subtracting(notes.map(\.id)).map { String($0.rawValue) }
        if !elsewhere.isEmpty { notes += try await noteClient.searchAll("nid:\(elsewhere.joined(separator: ","))", nil) }
        try Task.checkCancellation()
        let all = notes, found = lectures, last = whole
        return try await backendOffload { all.map { SlideCard($0, lecture: found[$0.id] ?? last) } }
    }

    static func root(of settings: SubjectSettings, in decks: [DeckInfo]) -> DeckInfo? {
        decks.first { $0.id.rawValue == settings.deckID } ?? decks.first { $0.name == settings.deckName }
    }

    /// "RL::Lecture 05 - Policy Gradient" and not each deck inside of it.
    static func lectureDecks(_ names: [String], in root: String) -> [(deck: String, number: LectureNumber)] {
        names.compactMap { name in
            guard name.hasPrefix(root + "::"), let number = lecture(of: name, in: root) else { return nil }
            let above = name.components(separatedBy: "::").dropLast().joined(separator: "::")
            return above != root && lecture(of: above, in: root) != nil ? nil : (name, number)
        }
    }

    /// The first part of the name below the folder's deck that has a number:
    /// "05 - KIT Exams" inside of "Lecture 02" is no lecture 5.
    static func lecture(of deck: String, in root: String) -> LectureNumber? {
        let parts = deck.components(separatedBy: "::")
        let above = root.components(separatedBy: "::").count
        return (deck.hasPrefix(root + "::") ? Array(parts.dropFirst(above)) : [])
            .lazy.compactMap { LectureNumber(name: $0) }.first ?? parts.prefix(above).last.flatMap { LectureNumber(name: $0) }
    }
}

/// The words of documents. Reading a long one takes a moment, so the last few
/// stay.
actor PageReader {
    static let shared = PageReader()

    private struct Key: Equatable {
        let url: URL
        let changed: Date?
    }

    private var read: [(key: Key, words: PageWords)] = []
    private static let limit = 4

    func words(of document: URL) -> PageWords? {
        let key = Key(url: document, changed: try? document.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        if let place = read.firstIndex(where: { $0.key == key }) {
            let found = read.remove(at: place)
            read.append(found)
            return found.words
        }
        guard let pdf = PDFDocument.readable(document) else { return nil }
        let words = PageWords(pages: (0..<pdf.pageCount).map { page in autoreleasepool { pdf.page(at: page)?.string ?? "" } })
        read = read.suffix(Self.limit - 1) + [(key, words)]
        return words
    }
}
