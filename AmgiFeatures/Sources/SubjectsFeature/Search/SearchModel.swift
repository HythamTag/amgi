//
//  SearchModel.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Handwriting
import Observation
import Theme

/// Looks for words in everything there is: slides, cards, own writing, exams
/// and what was said in the lectures.
@Observable @MainActor
final class SearchModel {
    enum Part: Hashable, CaseIterable, Identifiable {
        case everything, shelves, files, slides, cards, own, exams, spoken

        var id: Self { self }

        var label: String {
            switch self {
            case .everything: L("Everything")
            case .shelves: L("Folders and Decks")
            case .files: L("Files")
            case .slides: L("Slides")
            case .cards: L("Cards")
            case .own: L("My Writing")
            case .exams: L("Exams and Exercises")
            case .spoken: L("Said in the Lecture")
            }
        }

        var kind: FoundPlace.Kind? {
            switch self {
            case .everything, .shelves, .cards: nil
            case .files: .file
            case .slides: .page
            case .own: .own
            case .exams: .exam
            case .spoken: .spoken
            }
        }
    }

    /// How many documents are read, of those that have to be.
    struct Reading: Equatable {
        var done: Int
        var all: Int
    }

    var text = ""
    var part = Part.everything
    /// Only in there.
    var folder: Subject.ID?
    private(set) var found = FoundPlaces()
    private(set) var cards: [NoteID] = []
    private(set) var shelves: [FoundShelf] = []
    /// What the results belong to.
    private(set) var query: SearchQuery?
    private(set) var reading: Reading?
    /// Goes up when there are more words to look through.
    private(set) var revision = 0
    private(set) var last = UserDefaults.standard.stringArray(forKey: lastKey) ?? []

    @ObservationIgnored private var documents: [SearchDocument] = []
    @ObservationIgnored private var toldAt = ContinuousClock.now
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.collectionStore) private var collection

    private static let lastKey = "search.last"

    var generation: Int { collection.generation }

    func count(_ part: Part) -> Int {
        switch part {
        case .everything: found.count + cards.count + shelves.count
        case .shelves: shelves.count
        case .cards: cards.count
        default: part.kind.flatMap { found.counts[$0] } ?? 0
        }
    }

    func places(_ part: Part) -> [FoundPlace] { part.kind.flatMap { found.places[$0] } ?? [] }

    // MARK: Looking

    /// - Parameters:
    ///   - deck: the deck of the folder, when only that counts.
    ///   - folders: all that are not put away.
    func search(deck: String?, folders: [Subject]) async {
        guard let new = SearchQuery(text) else {
            query = nil
            found = FoundPlaces()
            cards = []
            shelves = []
            part = .everything
            return
        }
        // Someone is still typing.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let folder = folder, inside = documents.filter { folder == nil || $0.subject.id == folder }
        async let places = inside.find(new)
        // A folder without a deck has no cards.
        let ids = folder != nil && deck == nil ? [] : (try? await noteClient.searchIDs(new.forCards(deck: deck), .modified)) ?? []
        let decks = await decks(in: folder, deck: deck)
        let all = await places
        guard !Task.isCancelled else { return }
        found = all
        cards = ids
        shelves = new.shelves(folders: folder == nil ? folders : [], decks: decks)
        query = new
        if part != .everything, count(part) == 0 { part = .everything }
    }

    private func decks(in folder: Subject.ID?, deck: String?) async -> [DeckInfo] {
        let all = ((try? await collection.tree()) ?? []).flattened()
        guard folder != nil else { return all }
        guard let deck else { return [] }
        return all.filter { $0.name == deck || $0.name.hasPrefix(deck + "::") }
    }

    /// Someone opened a result, so these were the right words.
    func remember() {
        guard let words = query?.text else { return }
        last = Array(([words] + last.filter { $0.caseInsensitiveCompare(words) != .orderedSame }).prefix(8))
        UserDefaults.standard.set(last, forKey: Self.lastKey)
    }

    func forgetLast() {
        last = []
        UserDefaults.standard.removeObject(forKey: Self.lastKey)
    }

    // MARK: Reading

    /// Goes through all documents. What did not change since the last time is
    /// there at once.
    func read(_ store: FolderStore) async {
        let old = Dictionary(documents.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        documents = await store.files.searchDocuments(in: store.active + [store.files.unsorted]).map { one in
            var one = one
            one.printed = old[one.id]?.printed ?? []
            one.ink = old[one.id]?.ink ?? []
            one.videos = old[one.id]?.videos ?? []
            return one
        }
        tell(isLast: true)
        await readPDFs()
        await readVideos()
        await readInk()
    }

    private func readPDFs() async {
        var left = documents.filter { !$0.file.isNotebook }[...]
        let all = left.count, start = ContinuousClock.now
        defer {
            reading = nil
            tell(isLast: true)
        }
        await withTaskGroup(of: (SearchDocument.ID, [SearchText]).self) { group in
            func next() {
                guard let one = left.popFirst() else { return }
                group.addTask { (one.id, await SearchIndex.shared.pages(of: one.file.url, name: one.id)) }
            }
            // More at once would make the rest of the app slow.
            for _ in 0..<3 { next() }
            var done = 0
            for await (id, pages) in group {
                guard !Task.isCancelled else { return group.cancelAll() }
                done += 1
                if !pages.isEmpty { change(id) { $0.printed = pages } }
                if ContinuousClock.now - start > .milliseconds(600) { reading = Reading(done: done, all: all) }
                tell()
                next()
            }
        }
    }

    private func readVideos() async {
        let folders = VideoFolders().open()
        for (id, videos) in await documents.spoken(in: folders.urls) { change(id) { $0.videos = videos } }
        withExtendedLifetime(folders) {}
        tell(isLast: true)
    }

    private func readInk() async {
        for one in documents {
            guard !Task.isCancelled else { return }
            let lines = await SearchIndex.shared.lines(in: one.writing.url, name: one.id)
            guard !lines.isEmpty else { continue }
            let index = one.writing.loadIndex()
            change(one.id) { $0.ink = lines.flatMap { file, lines in lines.compactMap { index.own($0.texts, at: $0.rect, in: file) } } }
            tell()
        }
        tell(isLast: true)
    }

    private func change(_ id: SearchDocument.ID, _ change: (inout SearchDocument) -> Void) {
        guard let place = documents.firstIndex(where: { $0.id == id }) else { return }
        // A copy, so `change` may read the documents.
        var new = documents[place]
        change(&new)
        documents[place] = new
    }

    /// Not after every document: each time everything is searched again.
    private func tell(isLast: Bool = false) {
        guard isLast || ContinuousClock.now - toldAt > .seconds(1) else { return }
        toldAt = .now
        revision += 1
    }
}

extension SearchQuery {
    /// The same for the cards. The words have no signs that mean something
    /// there.
    func forCards(deck: String?) -> String {
        let words = text.split { !$0.isLetter && !$0.isNumber }.flatMap { word in
            // On cards θ is "\theta".
            SearchText.folded(String(word)).contains(" ") ? SearchText.folded(String(word)).split(separator: " ").map(String.init) : [String(word)]
        }
        let terms = words.filter { $0.count > 1 || $0.allSatisfy(\.isNumber) }.map { $0.count > 3 ? "\"nc:\($0)\"" : "\"w:\($0)\"" }
        return ((deck.map { [DeckSearch.term($0)] } ?? []) + terms).joined(separator: " ")
    }
}

private extension [SearchDocument] {
    /// What was said in the videos of each lecture.
    @concurrent
    func spoken(in folders: [URL]) async -> [SearchDocument.ID: [SearchDocument.Spoken]] {
        var all: [SearchDocument.ID: [SearchDocument.Spoken]] = [:]
        for (subject, documents) in Dictionary(grouping: filter { !$0.file.isNotebook }, by: \.subject) {
            let pile = VideoPile(of: subject.id, in: [.init(url: subject.url, isSubject: true)] + folders.map { .init(url: $0) })
            guard !pile.isEmpty else { continue }
            var used: Set<LectureVideo.ID> = []
            // A lecture comes before an exercise with the same number.
            for one in documents.filter({ !$0.isExam }) + documents.filter(\.isExam) {
                guard !Task.isCancelled else { return all }
                let own = LectureVideos(for: one.file.name, in: pile, notes: one.writing.loadVideo()).videos
                let new = own.filter { used.insert($0.id).inserted }.compactMap { video -> SearchDocument.Spoken? in
                    guard let file = video.captions, let data = try? Data(contentsOf: file) else { return nil }
                    let lines = Captions(String(decoding: data, as: UTF8.self)).lines
                    return .init(video: video.name, lines: lines.map { .init(text: SearchText($0.text), time: $0.start) })
                }
                if !new.isEmpty { all[one.id] = new }
            }
        }
        return all
    }
}
