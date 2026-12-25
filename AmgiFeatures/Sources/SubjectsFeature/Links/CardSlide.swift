//
//  CardSlide.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import Dependencies
import Foundation

/// A page of a document in a folder.
struct SlidePlace: Hashable, Sendable {
    let subject: Subject
    let file: SubjectFile
    /// Counted from zero.
    let page: Int
    /// On a map.
    var box: UUID?
}

/// Where one card belongs.
enum CardSlide: Equatable, Sendable {
    /// Someone chose it, or the card says it itself.
    case page(SlidePlace)
    /// The pages whose words fit best, the best one first.
    case guesses([SlidePlace])
    /// Someone said that it belongs to no slide.
    case noSlide
    /// Its folder is there, but nothing fits.
    case unknown(Subject)
    /// Its deck belongs to no folder.
    case noFolder
}

extension FolderStore {
    func slide(of note: NoteID) async throws -> CardSlide {
        @Dependency(\.noteClient) var noteClient
        @Dependency(\.cardClient) var cardClient
        @Dependency(\.deckClient) var deckClient

        let files = files, subjects = subjects
        if let chosen = try await backendOffload({ files.chosenSlide(of: note, in: subjects) }) { return chosen }
        guard let record = try await noteClient.fetch(note), let card = try await cardClient.fetchByNote(note).first
        else { return .noFolder }
        let info = try await cardClient.info(card.id), deck = info.homeDeck ?? info.deck
        guard let subject = subject(ofDeckNamed: deck) else { return .noFolder }
        let root = SlideCardReader.root(of: settings(of: subject), in: try await deckClient.fetchAll())?.name ?? deck
        let own = SlideCard(record, lecture: SlideCardReader.lecture(of: deck, in: root))
        let lectures = try await backendOffload { LectureFiles(files.contents(of: subject).documents) }
        for mention in own.mentions {
            guard let file = lectures[mention.lecture], let page = mention.pages.first else { continue }
            return .page(SlidePlace(subject: subject, file: file, page: page))
        }
        guard let lecture = own.lecture, let file = lectures[lecture], let words = await PageReader.shared.words(of: file.url)
        else { return .unknown(subject) }
        let best = words.best(question: own.question, answer: own.answer)
        return best.isEmpty ? .unknown(subject) : .guesses(best.map { SlidePlace(subject: subject, file: file, page: $0.page) })
    }
}

extension SubjectFiles {
    /// `nil` when nobody chose, or when the document is gone.
    func chosenSlide(of note: NoteID, in subjects: [Subject]) -> CardSlide? {
        switch subjects.lazy.compactMap({ links(of: $0)[note] }).first {
        case .noSlide: return .noSlide
        case .slide(let source):
            guard let (subject, file) = find(source, in: subjects) else { return nil }
            let pages = writing(on: file, of: subject).loadIndex().notebook?.pages
            let page = source.sheet.flatMap { sheet in pages?.firstIndex { $0.id == sheet } } ?? source.page
            return .page(SlidePlace(subject: subject, file: file, page: page, box: source.box))
        case nil: return nil
        }
    }
}
