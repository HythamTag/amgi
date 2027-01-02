//
//  DocumentActions.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Foundation
import Handwriting
import Observation
import PencilKit
import SwiftUI
import Theme
import UIKit

/// What the app says about what was done, for one file or two.
@Observable @MainActor
final class DocumentMessage {
    var text: String?
    /// One more every time.
    private(set) var id = 0
    /// Takes back what it is about.
    private(set) var undo: (() -> Void)?
    var error: String?

    func say(_ text: String, undo: (() -> Void)? = nil) {
        self.undo = undo
        self.text = text
        id += 1
    }
}

/// What someone does with a piece, a box or a card of an open document. Two
/// files side by side have one each.
@Observable @MainActor
final class DocumentActions {
    struct Shared: Identifiable {
        let id = UUID()
        let item: Any
    }

    let model: DocumentModel
    let message: DocumentMessage
    /// Shows another document, for the slide of a piece.
    @ObservationIgnored private let onOpen: (DocumentModel) -> Void

    var shared: Shared?
    var cardMaker: CardMakerModel?
    var typeMaker: TypeMakerModel? {
        didSet {
            if let old = oldValue, old !== typeMaker {
                old.cancelReading()
                model.liveType?.release(old.strokes)
            }
        }
    }
    @ObservationIgnored private var pendingTypeTask: Task<Void, Never>?
    @ObservationIgnored private var pendingTypeMaker: TypeMakerModel?
    var formula: FormulaSheet.Request?
    var summary: SummaryModel?
    var mapPiece: Piece?
    /// Goes on the map together with the piece.
    private(set) var mapSummary: SummaryModel?
    var makesMap = false

    init(_ model: DocumentModel, message: DocumentMessage, onOpen: @escaping (DocumentModel) -> Void) {
        self.model = model
        self.message = message
        self.onOpen = onOpen
    }

    func say(_ text: String, undo: (() -> Void)? = nil) { message.say(text, undo: undo) }

    func perform(_ action: () throws -> Void) {
        do { try action() } catch { message.error = error.localizedDescription }
    }

    /// Paste onto the page, or onto the middle of it. Markdown is turned into
    /// typed words with their look.
    func paste(at spot: PageSpot? = nil, in target: DocumentModel? = nil) {
        let document = target ?? model
        perform { if try !document.paste(at: spot) { say(L("There is nothing to paste")) } }
    }

    // MARK: Wishes

    func grant(_ wish: ItemWish) {
        switch wish {
        case .formula(let spot, let item):
            var tex = ""
            if case .formula(let old, _) = item?.content { tex = old }
            formula = FormulaSheet.Request(tex: tex) { [self] tex, picture in
                perform {
                    if let item { try model.change(item, to: tex, picture: picture) } else { try model.addFormula(tex, picture: picture, at: spot) }
                }
            }
        case .formulaInWords(let item, let place, let old):
            model.endTyping()
            formula = FormulaSheet.Request(tex: old?.tex ?? "") { [self] tex, picture in
                perform { try model.put(tex, picture: picture, in: item, at: place, replaces: old != nil) }
            }
        case .formulaInBox(let box):
            formula = FormulaSheet.Request(tex: "") { [self] tex, picture in
                perform { try model.map?.add([.formula(tex, picture, written: MapWritten.file(of: tex, in: model.folder), in: model.folder)], to: box) }
            }
        case .card(let item):
            if let words = item.text {
                present(CardMakerModel(deckID: model.deckID, words: words), for: item.page, rect: item.rect)
            } else {
                present(CardMakerModel(deckID: model.deckID) { [model] in
                    await model.picture(page: item.page, rect: item.rect)
                }, for: item.page, rect: item.rect)
            }
        case .paste(let spot): paste(at: spot)
        case .type(let picked):
            let strokes = model.strokes(of: picked)
            presentTypeMaker(strokes: strokes, page: picked.page)
            model.stopChoosing()
        case .cardOf(let picked):
            // Writing alone can be changed on the card. Everything else is a
            // picture there, and so is what was looped on a slide.
            let rect = picked.area ?? picked.rect
            let maker = if picked.items.isEmpty, picked.area == nil {
                CardMakerModel(deckID: model.deckID, ink: PKDrawing(strokes: model.strokes(of: picked)))
            } else {
                CardMakerModel(deckID: model.deckID) { [model] in await model.picture(page: picked.page, rect: rect) }
            }
            present(maker, for: picked.page, rect: rect)
        case .piece(let choice, let piece):
            model.stopChoosing()
            choose(choice, for: piece)
        case .typeOf(let piece):
            presentTypeMaker(strokes: model.writing(in: piece), page: piece.page)
        case .answer(let answer, let piece, let question):
            let maker = CardMakerModel(deckID: model.deckID) { [model] in await model.picture(page: piece.page, rect: piece.rect) }
            maker.answerKind = .typed
            maker.answerText = answer.forCard
            maker.answerHTML = answer.html
            // “Explain” is no question for a card, but my own words are.
            if let question { maker.questionText = question }
            present(maker, for: piece.page, rect: piece.rect)
        case .source(let source): open(source)
        case .lectureMap(let source): open(source, asksForMap: true)
        case .question(let piece):
            let maker = CardMakerModel(deckID: model.deckID) { [model] in await model.picture(page: piece.page, rect: piece.rect) }
            prepare(maker, for: piece.page, rect: piece.rect)
            model.loopAnswer(for: maker)
        case .goOn(let maker): cardMaker = maker
        }
    }

    private func presentTypeMaker(strokes: [PKStroke], page: Int) {
        pendingTypeTask?.cancel()
        if let pending = pendingTypeMaker {
            pendingTypeMaker = nil
            model.liveType?.release(pending.strokes)
        }
        let maker = TypeMakerModel(strokes: strokes, page: page, isDark: false)
        pendingTypeMaker = maker
        model.liveType?.hold(strokes, on: page)
        pendingTypeTask = Task { [weak self] in
            // A sheet can only come once the menu is gone.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, self.pendingTypeMaker === maker else { return }
            self.pendingTypeMaker = nil
            self.pendingTypeTask = nil
            self.typeMaker = maker
        }
    }

    private func open(_ source: PageItem.Source, asksForMap: Bool = false) {
        model.save()
        perform {
            guard let new = try model.document(of: source) else { return }
            if asksForMap { new.asksForMap = true }
            if new !== model { onOpen(new) }
        }
    }

    func choose(_ choice: WordMeaningView.Choice, for word: WordLink, _ maps: SubjectMaps, _ onStudy: ((DeckID) -> Void)?) {
        model.openWord = nil
        switch choice {
        case .slide(let source): grant(.source(source))
        case .map: grant(.source(maps.source(of: word.map, box: word.id)))
        case .study: if let onStudy { model.study(word.box.cards, onStudy) }
        }
    }

    // MARK: Pieces

    func colour(_ piece: Piece, _ tint: HighlightTint?) {
        model.piece = nil
        if let tint { model.highlight(piece, tint) } else if let id = piece.highlight { model.removeHighlight(id) }
    }

    func choose(_ choice: PieceMenu.Choice, for piece: Piece) {
        switch choice {
        case .card where !piece.text.isEmpty:
            model.piece = nil
            present(CardMakerModel(deckID: model.deckID, words: TypedText(plain: piece.text)), for: piece.page, rect: piece.rect)
        case .copyWords, .copy where !piece.text.isEmpty:
            UIPasteboard.general.string = model.printedWords(in: piece)?.text
            model.piece = nil
            say(L("Copied"))
        case .card:
            model.piece = nil
            present(CardMakerModel(deckID: model.deckID) { [model] in
                await model.picture(page: piece.page, rect: piece.rect)
            }, for: piece.page, rect: piece.rect)
        case .summary:
            model.piece = nil
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                summary = SummaryModel(piece: piece)
            }
        case .map:
            model.piece = nil
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                mapPiece = piece
            }
        case .ask: model.ask(about: piece, at: model.place?(piece) ?? .zero)
        case .write: model.writeBeside(piece)
        case .cover:
            model.cover(piece)
            say(L("Covered in Test"))
        case .copy, .copyPicture, .share:
            model.piece = nil
            Task {
                guard let picture = await model.picture(page: piece.page, rect: piece.rect) else { return }
                if choice == .share {
                    shared = Shared(item: picture)
                } else {
                    ItemClipboard.copy(picture, from: model.source(of: piece))
                    say(L("Copied. Put it on any page or board with + and Paste."))
                }
            }
        }
    }

    /// To the card with the piece as its question, or to the map with both.
    func goOn(with summary: SummaryModel, _ goal: SummarySheet.Goal) {
        let piece = summary.piece
        switch goal {
        case .card:
            Task {
                let answer = await summary.answer()
                let maker = CardMakerModel(deckID: model.deckID, answer: answer.text.isEmpty ? summary.pen.ink : PKDrawing()) { [model] in
                    await model.picture(page: piece.page, rect: piece.rect)
                }
                if !answer.text.isEmpty {
                    maker.answerKind = .typed
                    maker.answerText = answer.text
                    maker.answerPicture = answer.picture
                }
                present(maker, for: piece.page, rect: piece.rect)
            }
        case .map:
            mapSummary = summary
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                mapPiece = piece
            }
        }
    }

    // MARK: Cards

    /// A sheet can only come once the menu at the loop is gone.
    func present(_ maker: CardMakerModel, for page: Int, rect: CGRect = .null) {
        prepare(maker, for: page, rect: rect)
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            cardMaker = maker
        }
    }

    /// It knows its page, and can go back to the pages for its answer.
    private func prepare(_ maker: CardMakerModel, for page: Int, rect: CGRect) {
        if let cards = model.cards {
            maker.link = CardPageLink(title: model.map != nil ? L("Link to This Map") : model.isBoard ? L("Link to This Board") : L("Link to Page \(model.index.name(of: page))")) { [model] in
                await cards.link($0, to: page, rect: rect, in: model)
            }
        }
        maker.onCircle = { [weak model] in model?.loopAnswer(for: $0) }
    }

    /// The formula is the question and what was written beside it the answer.
    func makeCard(from derivation: Derivation) {
        let ink = model.drawing(for: .derivation(derivation.id)), reading = model.folder.reading(of: derivation.id)
        present(CardMakerModel(deckID: model.deckID, answer: ink, reading: reading) { [model] in
            await model.picture(page: derivation.page, rect: derivation.rect)
        }, for: derivation.page, rect: derivation.rect)
    }

    /// The name of a box is the question, and what is in it the answer.
    func makeCard(of box: MapBox) {
        let draft = model.map?.map.drafts(in: [box.id]).first ?? MapDraft(box: box, question: box.title, answer: .content)
        let maker = CardMakerModel(deckID: model.deckID, draft: draft, folder: model.folder.url)
        present(maker, for: 0)
        guard let cards = model.cards else { return }
        maker.link = CardPageLink(title: L("Put It in This Box")) { [model] note in
            guard let map = model.map else { return }
            map.change { $0.change(box.id) { $0.cards.append(note.rawValue) } }
            await cards.link(note, to: 0, rect: map.plan.rects[box.id] ?? .null, box: box.id, in: model)
        }
    }

    func askTomorrow(_ notes: [Int64]) {
        guard let cards = model.cards else { return }
        Task {
            guard let count = await cards.askTomorrow(notes.map { NoteID($0) }) else { return }
            say(L("\(count) cards come tomorrow"), undo: count == 0 ? nil : { Task { await cards.undoLast() } })
        }
    }
}
