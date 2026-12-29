//
//  DocumentCards.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation
import PDFKit

/// The cards that belong to the pages of an open document.
@Observable @MainActor
final class DocumentCards {
    /// By page, counted from zero.
    private(set) var pages: [Int: [NoteID]] = [:]
    /// Cards whose words fit a page best, but nobody said so yet.
    private(set) var guesses: [Int: [SlideCard]] = [:]
    var error: String?

    let settings: SubjectSettings
    private let files: SubjectFiles
    private let subject: Subject
    @ObservationIgnored private let saver = CardSaver()
    @ObservationIgnored private var cards: [SlideCard] = []
    @ObservationIgnored private var open: [SlideCard] = []
    @ObservationIgnored private var hasGuesses = false
    @ObservationIgnored private var readGeneration: Int?

    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient

    init(files: SubjectFiles, subject: Subject, settings: SubjectSettings) {
        self.files = files
        self.subject = subject
        self.settings = settings
    }

    /// Changes whenever the collection does.
    var generation: Int { store.generation }

    /// The cards of another document, by its pages: a map shows those of its
    /// lecture.
    func cards(about source: PageItem.Source) async -> [Int: [SlideCard]] {
        try? await read()
        let cards = cards, files = files, subject = subject
        let found = try? await backendOffload { () -> [Int: [SlideCard]] in
            guard let (place, file) = files.find(source, in: [subject]), let document = PDFDocument.readable(file.url) else { return [:] }
            // On a map the cards of an own page belong to the slide in front.
            let index = files.writing(on: file, of: place).loadIndex(), own = index.sheetPages.mapValues(index.slide)
            let sorted = SortedCards(
                cards, of: file, in: place.id, identity: files.identity(of: file, in: place), pageCount: document.pageCount, own: own,
                lectures: LectureFiles(files.contents(of: subject).documents), choices: files.links(of: subject).all
            )
            let all = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            return sorted.pages.mapValues { $0.compactMap { all[$0] } }
        }
        return found ?? [:]
    }

    func load(for model: DocumentModel) async {
        do {
            try await read()
            await sort(for: model)
        } catch is CancellationError {
            return
        } catch {
            // The document itself works without them.
            pages = [:]
        }
    }

    private func read() async throws {
        let now = generation
        guard readGeneration != now else { return }
        let files = files, subject = subject
        let linked = try await backendOffload { files.links(of: subject).all.filter { $0.value != .noSlide }.map(\.key) }
        cards = try await SlideCardReader().cards(of: settings, linked: linked)
        readGeneration = now
    }

    private func sort(for model: DocumentModel) async {
        let cards = cards, files = files, subject = subject, file = model.file, count = model.printedCount
        let identity = model.index.id, isNotebook = model.isNotebook, own = model.index.sheetPages
        let sorted = try? await backendOffload {
            SortedCards(
                cards, of: file, in: subject.id, identity: identity, pageCount: count, isNotebook: isNotebook, own: own,
                lectures: LectureFiles(files.contents(of: subject).documents), choices: files.links(of: subject).all
            )
        }
        guard let sorted, !Task.isCancelled else { return }
        pages = sorted.pages
        open = sorted.open
        if hasGuesses { await guess(for: model) }
    }

    /// Reads the whole document, so only once someone looks at the cards.
    func guess(for model: DocumentModel) async {
        hasGuesses = true
        guard !open.isEmpty, !model.isNotebook, let words = await PageReader.shared.words(of: model.file.url) else {
            guesses = [:]
            return
        }
        let open = open
        let found = try? await backendOffload {
            open.reduce(into: [Int: [SlideCard]]()) { pages, card in
                guard let best = words.best(question: card.question, answer: card.answer, count: 1).first else { return }
                pages[best.page, default: []].append(card)
            }
        }
        if !Task.isCancelled { guesses = found ?? [:] }
    }

    /// On a map also the cards that lie in its boxes.
    func linked(to page: Int, in model: DocumentModel) -> [NoteID] {
        let own = pages[page] ?? []
        guard let map = model.map else { return own }
        var seen = Set(own)
        return own + map.map.boxes.flatMap(\.cards).map { NoteID($0) }.filter { seen.insert($0).inserted }
    }

    // MARK: Changes

    /// Off the page, and out of every box of a map.
    func takeOff(_ note: NoteID, page: Int, in model: DocumentModel) async {
        model.map?.change { map in
            for box in map.boxes where box.cards.contains(note.rawValue) {
                map.change(box.id) { $0.cards.removeAll { $0 == note.rawValue } }
            }
        }
        if pages[page]?.contains(note) == true { await link(note, to: nil, in: model) }
    }

    /// - Parameter page: `nil` for a card that belongs to no slide.
    func link(_ note: NoteID, to page: Int?, rect: CGRect = .null, box: UUID? = nil, in model: DocumentModel) async {
        do {
            let choice = page.map { CardLinks.Choice.slide(model.source(page: $0, rect: rect, box: box)) } ?? .noSlide
            // The identity of the document has to be on disk with it.
            model.save()
            try files.changeLink(of: note, in: subject, to: choice)
        } catch {
            self.error = error.localizedDescription
        }
        await sort(for: model)
    }

    /// Cards that were made of the boxes of a map.
    func put(_ made: [UUID: NoteID], into map: MapModel, of model: DocumentModel) async {
        map.change { map in
            for (box, note) in made { map.change(box) { $0.cards.append(note.rawValue) } }
        }
        let plan = map.plan
        do {
            model.save()
            try files.changeLinks(in: subject) { links in
                for (box, note) in made { links[note] = .slide(model.source(page: 0, rect: plan.rects[box] ?? .null, box: box)) }
            }
        } catch {
            self.error = error.localizedDescription
        }
        await sort(for: model)
    }

    /// The way back, also when the map has changed since.
    func takeBack(_ cards: [SavedCard], from map: MapModel, of model: DocumentModel) async {
        do {
            try await saver.takeBack(cards)
        } catch {
            self.error = error.localizedDescription
            return
        }
        let notes = Set(cards.map(\.note.rawValue))
        map.change { map in
            for box in map.boxes where box.cards.contains(where: notes.contains) {
                map.change(box.id) { $0.cards.removeAll(where: notes.contains) }
            }
        }
        do {
            try files.changeLinks(in: subject) { links in cards.forEach { links[$0.note] = nil } }
        } catch {
            self.error = error.localizedDescription
        }
        store.apply(CollectionChanges(card: true, note: true, studyQueues: true))
        await sort(for: model)
    }

    /// They come tomorrow, whatever their plan was. Paused ones stay paused.
    /// Returns how many cards that are.
    func askTomorrow(_ notes: [NoteID]) async -> Int? {
        do {
            let ids = try await cardClient.search("nid:" + notes.map { String($0.rawValue) }.joined(separator: ",") + " -is:suspended")
            if !ids.isEmpty {
                try await cardClient.change(.setDueDate("1"), ids)
                store.apply(CollectionChanges(card: true, studyQueues: true))
            }
            return ids.count
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func undoLast() async {
        do {
            try await cardClient.undoLast()
            store.apply(CollectionChanges(card: true, studyQueues: true))
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// A deck with only these cards, for one round.
    func study(_ notes: [NoteID]) async -> DeckID? {
        do {
            let deck = try await deckClient.startRound(StudyRound(cards: cardClient.cardIDsOfNotes(notes)))
            store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
            return deck
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}
