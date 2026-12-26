//
//  CardContextMenuModel.swift
//  AppShared
//
//  Created by Vladimir Gusev on 27.06.2026.
//

import AnkiClients
public import AnkiKit
import AppCore
import Dependencies
import Foundation
import Theme
public import Observation

/// Card-operation I/O for the card menu. Owns the card/note/tag clients
/// and the loaded display state (marked, current flag)
/// plus the error-alert state so the menu carries no `@Dependency`.
///
/// `cardId`/`noteId` are **not** captured — the menu is a reused leaf whose
/// ids vary per use, so every action takes them as parameters and returns
/// `shouldAdvance` (`nil` on failure, with the error surfaced on the model);
/// the view forwards `onSuccess`/`onActionSuccess`.
@Observable
@MainActor
public final class CardContextMenuModel {
    var isMarkedNote = false
    public var currentFlag: UInt32 = 0
    var errorMessage: String?
    var showError = false
    var showSetDueDate = false
    var showsInfo = false
    var picksDeck = false
    /// Suspending or burying "the note" only means something else than doing it
    /// to the card when the note has more than one.
    private(set) var hasSiblings = false

    /// Whether the menu has a sheet or alert open.
    public var isPresenting: Bool { showsInfo || picksDeck || showSetDueDate || showError }

    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.tagClient) private var tagClient

    public init() {}

    // MARK: - Actions (return shouldAdvance on success, nil on failure)

    func suspend(_ cardId: CardID) async -> Bool? {
        await run(L("Couldn't Pause the Card")) { try await cardClient.suspend(cardId); return true }
    }

    func bury(_ cardId: CardID) async -> Bool? {
        await run(L("Couldn't Put the Card Off")) { try await cardClient.bury(cardId); return true }
    }

    func resetToNew(_ cardId: CardID) async -> Bool? {
        await run(L("Couldn't Reset the Card")) { try await cardClient.resetToNew(cardId); return true }
    }

    func move(_ cardId: CardID, to deckId: DeckID) async -> Bool? {
        await run(L("Couldn't Move the Card")) { try await cardClient.change(.move(to: deckId), [cardId]); return true }
    }

    func setDueDate(_ cardId: CardID, _ spec: String) async -> Bool? {
        let spec = spec.trimmingCharacters(in: .whitespaces)
        guard !spec.isEmpty else { return nil }
        return await run(L("Couldn't Change the Date")) {
            try await cardClient.setDueDate(cardId, spec)
            return true
        }
    }

    func deleteNote(_ noteId: NoteID) async -> Bool? {
        await run(L("Couldn't Delete the Card")) { try await noteClient.delete(noteId); return true }
    }

    func toggleMarked(_ noteId: NoteID) async -> Bool? {
        await run(L("Couldn't Mark the Card")) {
            if isMarkedNote {
                try await tagClient.removeTagFromNotes(NoteMark.tag, [noteId])
            } else {
                try await tagClient.addTagToNotes(NoteMark.tag, [noteId])
            }
            isMarkedNote.toggle()
            return false
        }
    }

    func suspendNote(_ noteId: NoteID) async -> Bool? {
        await noteAction(noteId, .suspend, L("Couldn't Pause the Cards"))
    }

    func buryNote(_ noteId: NoteID) async -> Bool? {
        await noteAction(noteId, .bury, L("Couldn't Put the Cards Off"))
    }

    func flag(_ cardId: CardID, _ value: UInt32) async -> Bool? {
        await run(L("Couldn't Change the Mark")) {
            try await cardClient.flag(cardId, value)
            currentFlag = value
            return false
        }
    }

    // MARK: - Load

    public func load(cardId: CardID, noteId: NoteID?) async {
        await loadMarkedState(noteId)
        currentFlag = (try? await cardClient.getCardFlags(cardId)) ?? 0
        if let noteId, let cards = try? await cardClient.cardIDsOfNotes([noteId]) {
            hasSiblings = cards.count > 1
        } else {
            hasSiblings = false
        }
    }

    // MARK: - Helpers

    private func run(_ prefix: String, _ body: () async throws -> Bool) async -> Bool? {
        do {
            return try await body()
        } catch {
            setError("\(prefix): \(error.localizedDescription)")
            return nil
        }
    }

    /// All cards of the note at once, so one undo brings all of them back.
    private func noteAction(_ noteId: NoteID, _ change: CardChange, _ prefix: String) async -> Bool? {
        await run(prefix) {
            try await cardClient.change(change, cardClient.cardIDsOfNotes([noteId]))
            return true
        }
    }

    private func loadMarkedState(_ noteId: NoteID?) async {
        guard let noteId else {
            isMarkedNote = false
            return
        }
        do {
            let note = try await noteClient.fetch(noteId)
            isMarkedNote = note.map { NoteMark.isMarked(tags: $0.tags) } ?? false
        } catch {
            isMarkedNote = false
        }
    }

    private func setError(_ message: String) {
        errorMessage = message
        showError = true
    }
}
