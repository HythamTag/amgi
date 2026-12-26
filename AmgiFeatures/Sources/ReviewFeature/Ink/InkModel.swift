//
//  InkModel.swift
//  ReviewFeature
//

import AnkiKit
import AppCore
import Foundation
import Handwriting
import Observation
import PencilKit
import UIKit

/// Where the pencil writes.
enum InkPlacement: String {
    case off
    case page
    case card
}

/// What a canvas needs to show. `generation` rises only when the app replaces
/// the ink (next card, undone review), never for the user's own strokes.
struct InkCanvasState: Equatable {
    var allowsFinger: Bool
    var isVisible: Bool
    var style: UIUserInterfaceStyle
    var generation: Int
}

@Observable @MainActor
final class InkModel {
    private(set) var placement: InkPlacement
    /// One set of pens for both surfaces, so the pen stays the same when the
    /// place of writing changes.
    let tools: WritingTools
    /// `nil` until the first stroke: the pens stay away from people who
    /// review without a pencil, and appear by themselves for those who write.
    private var penPreference: Bool?
    private(set) var generation = 0
    /// Not observed: a stroke must never make SwiftUI draw the card again.
    @ObservationIgnored private var notebook = InkNotebook()

    @ObservationIgnored private var lastPlacement: InkPlacement
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var activeCanvas: InkCanvasView?
    @ObservationIgnored let book: AnswerBook
    @ObservationIgnored private var position: InkNotebook.Position?
    /// What was kept in this session, by the number of the answer, in case the
    /// answer is undone.
    @ObservationIgnored private var kept: [Int: EarlierAnswer] = [:]

    var showsPens: Bool { placement != .off && penPreference == true }
    var allowsFinger: Bool { tools.allowsFinger }

    init(
        defaults: UserDefaults = .standard,
        supportsPencil: Bool = UIDevice.current.userInterfaceIdiom == .pad,
        book: AnswerBook = AnswerBook()
    ) {
        self.defaults = defaults
        self.book = book
        let stored = defaults.string(forKey: ReviewPreferences.Keys.inkPlacement).flatMap(InkPlacement.init(rawValue:))
        let last = defaults.string(forKey: ReviewPreferences.Keys.inkLastPlacement).flatMap(InkPlacement.init(rawValue:))
        placement = stored ?? (supportsPencil ? .card : .off)
        lastPlacement = last ?? .card
        // A finger turns the card over, so it writes only for those who ask.
        tools = WritingTools(defaults: defaults, supportsPencil: true, fingerKey: ReviewPreferences.Keys.inkAllowsFinger)
        penPreference = defaults.object(forKey: ReviewPreferences.Keys.inkShowsPalette) as? Bool
    }

    // MARK: Settings

    func setPlacement(_ newValue: InkPlacement) {
        placement = newValue
        defaults.set(newValue.rawValue, forKey: ReviewPreferences.Keys.inkPlacement)
        guard newValue != .off else { return }
        lastPlacement = newValue
        defaults.set(newValue.rawValue, forKey: ReviewPreferences.Keys.inkLastPlacement)
        setShowsPens(true)
    }

    /// The toolbar button: brings the pens up or puts them away. Writing
    /// itself stays on, as it does in Notes.
    func togglePens() {
        if placement == .off {
            setPlacement(lastPlacement)
        } else {
            setShowsPens(!showsPens)
        }
    }

    private func setShowsPens(_ newValue: Bool) {
        penPreference = newValue
        defaults.set(newValue, forKey: ReviewPreferences.Keys.inkShowsPalette)
    }

    // MARK: Ink

    func drawing(on surface: InkSurface) -> PKDrawing { notebook[surface] }

    func record(_ drawing: PKDrawing, on surface: InkSurface) {
        notebook[surface] = drawing
    }

    func strokeEnded(on canvas: InkCanvasView) {
        activeCanvas = canvas
        if penPreference == nil { setShowsPens(true) }
    }

    func activate(_ canvas: InkCanvasView) {
        activeCanvas = canvas
        tools.activate(canvas)
    }

    func clear() {
        activeCanvas?.replaceInk(with: PKDrawing())
    }

    /// The writing of the card on screen, wherever it was written.
    var writing: PKDrawing {
        let card = notebook[.card], page = notebook[.page]
        return placement == .page ? (page.strokes.isEmpty ? card : page) : (card.strokes.isEmpty ? page : card)
    }

    var hasWriting: Bool { !writing.strokes.isEmpty }

    func earlierAnswers(of card: CardID) -> [EarlierAnswer] { book.answers(of: card) }

    /// - Parameter rating: of the answer that ended the attempt.
    func move(to new: InkNotebook.Position, rating: Rating = .good) {
        let old = position, written = writing
        position = new
        if let old, new.undone > old.undone, let answer = kept.removeValue(forKey: old.reviewed) {
            // It never happened, and its writing is on the card again.
            book.remove(answer)
        }
        guard notebook.move(to: new) else { return }
        generation += 1
        if let old, let card = old.cardId, new.reviewed > old.reviewed, !written.strokes.isEmpty {
            kept[new.reviewed] = try? book.add(written, on: card, rating: rating)
        }
    }

    func canvasState(for surface: InkSurface, style: UIUserInterfaceStyle = .unspecified) -> InkCanvasState {
        let isVisible = surface == .page ? placement == .page : placement == .card
        return InkCanvasState(
            allowsFinger: allowsFinger,
            isVisible: isVisible,
            style: style,
            generation: generation
        )
    }
}
