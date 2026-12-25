//
//  CardPreparation.swift
//  ReviewCore
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import OSLog
import SwiftUI
import AppCore
#if canImport(UIKit)
import UIKit
#endif
public import AmgiCardWeb
import AnkiClients
public import AnkiKit
import AnkiServices
import Dependencies
import Foundation
// MARK: - Off-main card preparation
//
// These run inside `Task.detached`, so they are file-scope `nonisolated`
// functions that take the Sendable service facades explicitly rather than
// reaching through `self`. They produce a `Sendable PreparedCard` that
// `advanceToNextCard` assigns to `@Observable` state on the main actor.

/// Immutable, off-actor render result for one queued card.
struct PreparedCard: Sendable {
    let note: NoteRecord?
    let renderedFrontHTML: String
    let renderedBackHTML: String
    let cardCSS: String
    let typedAnswerState: TypedAnswerState?
    let frontHTML: String
    let resolvedMode: ResolvedRenderMode
    var answerSteps: [String] = []
}

/// Simple cards are drawn by the app itself, everything else by the card's own
/// template. `CardComplexity` decides, so nothing a template does gets lost.
func resolveRenderMode(
    renderedFront: String,
    renderedBack: String,
    css: String
) -> ResolvedRenderMode {
    let allowed = UserDefaults.standard.object(forKey: ReviewPreferences.Keys.simpleCardStyle) as? Bool ?? true
    guard allowed, CardComplexity.isSimple(
        renderedFront: renderedFront,
        renderedBack: renderedBack,
        css: css
    ) else { return .html }
    return .native(front: .parse(html: renderedFront), back: .parse(html: renderedBack))
}

struct TypedAnswerPlaceholder {
    let rawToken: String
    let fieldName: String
    let combining: Bool
    let clozeOrdinal: UInt32?
}

func prepareCard(
    for queued: QueuedReviewCard,
    notes: NotesService,
    notetypes: NotetypesService,
    cardRendering: CardRenderingService
) async -> PreparedCard {
    let note: NoteRecord?
    do {
        note = try notes.getNote(queued.card.nid)
    } catch {
        Log.review.error("getNote failed: \(error)")
        note = nil
    }

    do {
        let rendered = try cardRendering.renderCard(queued.card.id)
        let typedState = resolveTypedAnswerState(
            for: queued,
            frontHTML: rendered.frontHTML,
            notes: notes,
            notetypes: notetypes,
            cardRendering: cardRendering
        )
        return PreparedCard(
            note: note,
            renderedFrontHTML: rendered.frontHTML,
            renderedBackHTML: rendered.backHTML,
            cardCSS: rendered.cardCSS,
            typedAnswerState: typedState,
            frontHTML: strippingTypedAnswerPlaceholders(from: rendered.frontHTML),
            resolvedMode: resolveRenderMode(
                renderedFront: rendered.frontHTML,
                renderedBack: rendered.backHTML,
                css: rendered.cardCSS
            ),
            answerSteps: typedState == nil ? AnswerSteps.steps(ofBack: rendered.backHTML) : []
        )
    } catch {
        Log.review.error("Render failed for card \(queued.card.id.rawValue): \(error)")
        return PreparedCard(
            note: note,
            renderedFrontHTML: "<p>Error rendering card</p>",
            renderedBackHTML: "<p>Error rendering card</p>",
            cardCSS: "",
            typedAnswerState: nil,
            frontHTML: "<p>Error rendering card</p>",
            resolvedMode: .html
        )
    }
}

// MARK: - Typed-answer diff (off-actor)

/// Substitutes the `[[type:…]]` placeholder in a rendered back side with the
/// engine's answer diff. Nonisolated so the `compareAnswer` FFI call can run
/// off the main actor — it used to run inline in `revealAnswer()`, blocking
/// the main thread at the moment of the tap.
func typedAnswerBackHTML(
    state: TypedAnswerState,
    typedAnswer: String,
    renderedBackHTML: String,
    cardRendering: CardRenderingService
) -> String {
    guard renderedBackHTML.contains(state.placeholder) else {
        return renderedBackHTML
    }
    if state.expected.isEmpty {
        return renderedBackHTML.replacingOccurrences(of: state.placeholder, with: "")
    }
    do {
        let diff = try cardRendering.compareAnswer(state.expected, typedAnswer, state.combining)
        let wrapped = "<div style=\"font-family: '\(state.fontName)'; font-size: \(state.fontSize)px\">\(diff)</div>"
        return renderedBackHTML.replacingOccurrences(of: state.placeholder, with: wrapped)
    } catch {
        Log.review.error("compareAnswer failed: \(error)")
        return renderedBackHTML.replacingOccurrences(of: state.placeholder, with: "")
    }
}
