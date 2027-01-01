//
//  CardMakerModel.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation
import PencilKit
import Theme
import UIKit

/// The page that a new card belongs to.
struct CardPageLink {
    /// What the switch says, such as "Link to Page 13".
    let title: String
    let save: @MainActor (NoteID) async -> Void
}

/// A new card from a piece of a slide, or from typed words: the piece is the
/// question, the answer is written or typed.
@Observable @MainActor
final class CardMakerModel: Identifiable {
    enum AnswerKind: String, Hashable { case written, typed }

    /// How someone made the last one.
    nonisolated static let kindKey = "cards.kind"

    /// The piece as a picture; it is there a moment after the sheet.
    private(set) var picture: UIImage?
    var questionText = ""
    /// Only without a picture: otherwise words are a small extra.
    var questionKind = AnswerKind.typed
    private(set) var questionPen = PenText()
    var answerKind = AnswerKind.written
    var answerText = "" {
        didSet { if answerText != oldValue { answerHTML = nil } }
    }
    var answerHTML: String?
    private(set) var answerPen: PenText
    /// Comes below the typed answer, such as the pictures in a box of a map.
    var answerPicture: UIImage?
    private(set) var decks: [DeckInfo] = []
    var deck: DeckInfo?
    private(set) var isSaving = false
    /// In this sheet, one after the other.
    private(set) var added = 0
    private(set) var hasLoaded = false
    var error: String?
    /// `nil` when there is no page to go back to.
    var link: CardPageLink?
    var isLinked = true
    /// Lets someone circle the answer on a page. `nil` without pages.
    @ObservationIgnored var onCircle: ((CardMakerModel) -> Void)?

    /// What someone can lose: words and lines of the pen on both sides.
    private struct Work: Equatable {
        var words: [String]
        var lines: [Int]
        var hasAnswerPicture: Bool
        var hasRichAnswer: Bool
    }

    /// What was there when the sheet came up.
    @ObservationIgnored private var start: Work?
    @ObservationIgnored private var loadPicture: (@MainActor () async -> UIImage?)?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private let preferredDeck: DeckID?
    @ObservationIgnored private let saver = CardSaver()
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    /// - Parameters:
    ///   - answer: ink that is there already, such as a derivation.
    ///   - reading: what was read in it, when it is shown as type.
    init(deckID: DeckID?, answer: PKDrawing = PKDrawing(), reading: SavedReading? = nil, picture: @escaping @MainActor () async -> UIImage?) {
        preferredDeck = deckID
        answerPen = PenText(ink: answer, reading: reading)
        loadPicture = picture
    }

    /// An empty one.
    init(deckID: DeckID?) {
        preferredDeck = deckID
        answerPen = PenText()
        loadPicture = nil
        questionKind = Self.lastKind
        answerKind = Self.lastKind
    }

    /// With the pencil on an iPad, until someone types.
    static var lastKind: AnswerKind {
        UserDefaults.standard.string(forKey: kindKey).flatMap(AnswerKind.init) ?? (UIDevice.current.userInterfaceIdiom == .pad ? .written : .typed)
    }

    /// The last one is saved. The next is empty, for the same deck and page.
    func startNext() {
        (questionText, answerText, answerPicture) = ("", "", nil)
        answerHTML = nil
        (questionPen, answerPen) = (PenText(), PenText())
        (loadPicture, picture) = (nil, nil)
        questionKind = Self.lastKind
        answerKind = Self.lastKind
        start = work
    }

    /// For both sides. An empty card starts the same way next time.
    func choose(_ kind: AnswerKind) {
        answerKind = kind
        guard !hasPicture else { return }
        questionKind = kind
        UserDefaults.standard.set(kind.rawValue, forKey: Self.kindKey)
    }

    /// Of typed words. Below a heading is the answer to it.
    init(deckID: DeckID?, words: TypedText) {
        preferredDeck = deckID
        answerPen = PenText()
        loadPicture = nil
        answerKind = .typed
        let lines = words.lines
        if lines.count > 1, lines[0].style == .heading {
            questionText = TypedText(lines: [lines[0]]).forCard
            let answer = TypedText(lines: Array(lines.dropFirst()))
            answerText = answer.forCard
            answerHTML = answer.html
        } else {
            answerText = words.forCard
            answerHTML = words.html
        }
    }

    /// Of something written: it is the answer, and the question gets the pen
    /// too.
    init(deckID: DeckID?, ink: PKDrawing) {
        preferredDeck = deckID
        answerPen = PenText(ink: ink)
        loadPicture = nil
        questionKind = .written
    }

    /// Of a box that can become a card.
    init(deckID: DeckID?, draft: MapDraft, folder: URL) {
        preferredDeck = deckID
        answerPen = PenText()
        answerKind = .typed
        questionText = draft.question
        answerText = draft.words
        answerPicture = draft.box.picture(folder: folder)
        if draft.question.isEmpty, let file = draft.box.written {
            loadPicture = { WritingPictures.shared.picture(at: folder.appending(path: file), pixels: 2) }
        } else {
            loadPicture = nil
        }
    }

    var hasPicture: Bool { loadPicture != nil }

    private var hasQuestion: Bool {
        if hasPicture { return picture != nil }
        return questionKind == .written ? !questionPen.isEmpty : !questionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasAnswer: Bool {
        switch answerKind {
        case .written: !answerPen.isEmpty
        case .typed: answerPicture != nil || !answerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private var work: Work {
        Work(
            words: [questionText, answerText], lines: [questionPen, answerPen].map(\.ink.strokes.count),
            hasAnswerPicture: answerPicture != nil, hasRichAnswer: answerHTML != nil
        )
    }

    /// An answer that is written already needs no other one.
    var canCircle: Bool { onCircle != nil && answerPicture == nil && answerPen.isEmpty }

    /// What was circled on a page is the answer. Words can be added to it.
    func answer(with picture: UIImage?) {
        guard let picture else {
            error = L("The picture of this piece couldn't be made. Loop it once more.")
            return
        }
        answerPicture = picture
        answerKind = .typed
    }

    /// Someone wrote something themselves. What came with the sheet comes again.
    var isChanged: Bool { start.map { $0 != work } ?? false }

    /// A card without an answer is allowed on no other screen either: there
    /// would be nothing to compare with.
    var canSave: Bool { hasLoaded && !isSaving && deck != nil && hasQuestion && hasAnswer }

    /// Once, and to the end: a sheet can come up twice when the iPad is turned,
    /// and then the first picture must not be given up.
    func load() async {
        guard !hasLoaded else { return }
        let task = loading ?? Task { await loadAll() }
        loading = task
        await task.value
    }

    private func loadAll() async {
        start = start ?? work
        async let image = loadPicture?()
        decks = ((try? await deckClient.fetchAll()) ?? []).filter { !$0.isFiltered }
        // Never a silent guess: without the deck of the subject, people choose.
        deck = decks.first { $0.id == preferredDeck } ?? (decks.count == 1 ? decks.first : nil)
        picture = await image
        hasLoaded = true
        if picture == nil, hasPicture { error = L("The picture of this piece couldn't be made. Loop it once more.") }
    }

    /// Whether the card is in the collection now.
    func save() async -> Bool {
        guard canSave, let deck else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let question = hasPicture || questionKind == .typed ? CardSide(text: questionText, picture: picture?.pngData()) : await Self.side(questionPen)
            let answer = answerKind == .written
                ? await Self.side(answerPen)
                : CardSide(text: answerText, picture: answerPicture?.pngData(), richHTML: answerHTML)
            let note = try await saver.add([question, answer], to: deck.id).note
            if isLinked { await link?.save(note) }
            store.apply(CollectionChanges(card: true, note: true, studyQueues: true))
            added += 1
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

private extension CardMakerModel {
    /// As type, and in the own writing where the readers are not sure.
    static func side(_ pen: PenText) async -> CardSide {
        await pen.finish()
        return CardSide(text: pen.words() ?? "", picture: pen.picture?.pngData())
    }
}

extension PKDrawing {
    /// Ink on white. On a dark card, ink without paper could not be read.
    func pictureOnPaper() -> UIImage? { picture()?.onWhite() }
}

extension UIImage {
    func onWhite() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            draw(at: .zero)
        }
    }
}
