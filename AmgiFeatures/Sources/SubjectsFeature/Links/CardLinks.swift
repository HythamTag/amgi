//
//  CardLinks.swift
//  SubjectsFeature
//

import AnkiKit
import CoreGraphics
import Foundation

/// The slides that someone chose for the cards of a folder. What a card says
/// itself is not kept here: it is read again each time.
struct CardLinks: Codable, Equatable, Sendable {
    enum Choice: Equatable, Sendable {
        case slide(PageItem.Source)
        /// The card belongs to no slide, whatever it says.
        case noSlide
    }

    private struct Link: Codable, Equatable, Sendable {
        var note: Int64
        var slide: PageItem.Source?

        var choice: Choice { slide.map(Choice.slide) ?? .noSlide }
    }

    private var links: [Link] = []

    init() {}

    init(from decoder: any Decoder) throws {
        links = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Readable<Link>.self, forKey: .links)?.elements ?? []
    }

    subscript(note: NoteID) -> Choice? {
        get {
            links.first { $0.note == note.rawValue }.map(\.choice)
        }
        set {
            links.removeAll { $0.note == note.rawValue }
            switch newValue {
            case .slide(let source): links.append(Link(note: note.rawValue, slide: source))
            case .noSlide: links.append(Link(note: note.rawValue, slide: nil))
            case nil: break
            }
        }
    }

    /// Every choice, for a look at all cards at once.
    var all: [NoteID: Choice] {
        Dictionary(links.map { (NoteID(rawValue: $0.note), $0.choice) }, uniquingKeysWith: { $1 })
    }
}

extension SubjectFiles {
    private static let linksFile = "cards.json"

    func links(of subject: Subject) -> CardLinks {
        guard let data = try? Data(contentsOf: subject.url.appending(path: Self.linksFile)) else { return CardLinks() }
        return (try? JSONDecoder().decode(CardLinks.self, from: data)) ?? CardLinks()
    }

    func save(_ links: CardLinks, of subject: Subject) throws {
        try JSONEncoder().encode(links).write(to: subject.url.appending(path: Self.linksFile), options: .atomic)
    }

    func changeLink(of note: NoteID, in subject: Subject, to choice: CardLinks.Choice?) throws {
        try changeLinks(in: subject) { $0[note] = choice }
    }

    /// Many at once, with one look at the disk.
    func changeLinks(in subject: Subject, _ change: (inout CardLinks) -> Void) throws {
        var links = links(of: subject)
        change(&links)
        try save(links, of: subject)
    }

    /// The cards of a document that came from another folder. They stay in the
    /// list of that one too: its deck has them.
    func takeLinks(to file: SubjectFile, from old: Subject, to new: Subject) throws {
        guard let identity = identity(of: file, in: new) else { return }
        var links = links(of: new)
        let before = links
        for (note, choice) in self.links(of: old).all where links[note] == nil {
            guard case .slide(let source) = choice, source.document == identity else { continue }
            links[note] = choice
        }
        if links != before { try save(links, of: new) }
    }

    /// The document that a source names, also after it got another name or
    /// another folder: its writing went along, and the identity is in there.
    func find(_ source: PageItem.Source, in subjects: [Subject]) -> (subject: Subject, file: SubjectFile)? {
        let ordered = subjects.filter { $0.id == source.subject } + subjects.filter { $0.id != source.subject }
        let all = ordered.flatMap { subject in
            let contents = contents(of: subject)
            return contents.all.map { (subject: subject, file: $0) }
        }
        let there = all.first { $0.subject.id == source.subject && $0.file.id == source.file }
        guard let identity = source.document else { return there ?? all.first { $0.file.name == source.name } }
        // Another document can have the old name now.
        if let there, self.identity(of: there.file, in: there.subject) == identity { return there }
        return all.first { self.identity(of: $0.file, in: $0.subject) == identity } ?? there
            ?? all.first { $0.file.name == source.name }
    }

    /// For a document that is not open now: an open one would save over it.
    func makeIdentity(of file: SubjectFile, in subject: Subject) throws -> UUID {
        let folder = writing(on: file, of: subject)
        var index = folder.loadIndex()
        if let id = index.id { return id }
        let id = UUID()
        index.id = id
        try folder.save(index)
        return id
    }

    /// `nil` until something points at this document.
    func identity(of file: SubjectFile, in subject: Subject) -> UUID? {
        writing(on: file, of: subject).loadIndex().id
    }
}

extension DocumentModel {
    /// The name of this document that never changes.
    var identity: UUID {
        if let id = index.id { return id }
        let id = UUID()
        changeIndex { $0.id = id }
        return id
    }

    /// A page of this document, for a link.
    func source(page: Int, rect: CGRect = .null, box: UUID? = nil) -> PageItem.Source {
        PageItem.Source(
            subject: subject, file: file.id, name: file.name, page: page,
            sheet: index.sheet(of: page)?.id, rect: rect.isNull ? .zero : rect, document: identity, box: box,
            label: index.own?.name(of: page), behind: index.own?.slide(before: page)
        )
    }
}
