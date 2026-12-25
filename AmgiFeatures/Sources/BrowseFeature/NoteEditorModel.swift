//
//  NoteEditorModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import AppCore
import AppShared
import Dependencies
import Foundation
import OSLog
import SwiftUI
import Theme

/// Data state + load/save logic for the card editor. The View owns
/// presentation and dismissal; the model owns the note type, the write and the
/// old versions, so the form stays testable.
@Observable
@MainActor
final class NoteEditorModel {
    /// What happens to the date of the cards when the text is saved.
    enum AfterSaving: Hashable, CaseIterable {
        case keepDate, today, new

        var title: String {
            switch self {
            case .keepDate: L("Keep the Date")
            case .today: L("Ask Me Today")
            case .new: L("Start as New")
            }
        }

        var change: CardChange? {
            switch self {
            case .keepDate: nil
            case .today: .setDueDate("0")
            case .new: .forget(keepOrder: true, forgetMisses: true)
            }
        }
    }

    var fieldNames: [String] = []
    var fieldValues: [String] = []
    var tags: String = ""
    var afterSaving = AfterSaving.keepDate
    /// The deck the cards move to when the note is saved.
    var newDeck: DeckInfo?
    private(set) var notetype: Notetype?
    private(set) var deckName: String?
    private(set) var status: CardStatus?
    private(set) var versions: [NoteVersion] = []
    /// Counts up when the fields change from outside of the editor page.
    private(set) var revision = 0
    private(set) var isSaving = false
    var errorMessage: String?

    /// Whether the form differs from what the collection holds.
    var hasUnsavedChanges: Bool { hasNewText || newDeck != nil || afterSaving != .keepDate }

    private var hasNewText: Bool {
        fieldValues != savedValues || Self.normalized(tags) != Self.normalized(savedTags)
    }

    private var savedValues: [String] = []
    private var savedTags = ""

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService
    @ObservationIgnored @Dependency(\.noteHistory) private var history
    @ObservationIgnored private var note: NoteRecord

    init(note: NoteRecord) {
        self.note = note
    }

    /// Positional projection into `fieldValues`, read through `@Bindable` as
    /// `$model[fieldAt: index]`. A subscript rather than a
    /// `Binding(get:set:)`-returning method so the field editors get a stable
    /// binding instead of a freshly-allocated closure pair on every body pass.
    subscript(fieldAt index: Int) -> String {
        get { index < fieldValues.count ? fieldValues[index] : "" }
        set { if index < fieldValues.count { fieldValues[index] = newValue } }
    }

    func loadNote() async {
        do {
            let service = notetypesService
            let mid = note.mid
            let loaded = try await backendOffload { try service.getNotetype(mid) }
            notetype = loaded
            fieldNames = loaded.fieldNames
        } catch {
            Log.browse.error("Error loading notetype: \(error)")
        }

        fieldValues = note.flds
            .split(separator: "\u{1f}", omittingEmptySubsequences: false)
            .map(String.init)
        while fieldValues.count < fieldNames.count { fieldValues.append("") }
        // Without the note type the fields still have to be there.
        while fieldNames.count < fieldValues.count { fieldNames.append(L("Field \(fieldNames.count + 1)")) }
        tags = note.tags.trimmingCharacters(in: .whitespaces)
        savedValues = fieldValues
        savedTags = tags
        revision += 1
        await loadCards()
    }

    /// Where the cards of the note are and when they come back.
    private func loadCards() async {
        let id = note.id
        versions = history.versions(of: id)
        var infos: [CardInfo] = []
        for card in (try? await cardClient.cardIDsOfNotes([id])) ?? [] {
            if let info = try? await cardClient.info(card) { infos.append(info) }
        }
        deckName = infos.first?.deck
        status = CardStatus.first(of: infos)
    }

    /// Puts an old version into the form. Saving it is up to the person.
    func goBack(to version: NoteVersion) {
        for (index, value) in version.fields.enumerated() where fieldValues.indices.contains(index) {
            fieldValues[index] = value
        }
        revision += 1
    }

    private static func normalized(_ tags: String) -> [Substring] {
        tags.split(whereSeparator: \.isWhitespace)
    }

    /// Persist the edited fields/tags. Returns whether the write succeeded;
    /// a failure is kept in `errorMessage`.
    func save() async -> Bool {
        guard hasUnsavedChanges else { return true }
        guard !isSaving else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            if hasNewText { try await saveText() }
            try await changeCards()
            return true
        } catch {
            Log.browse.error("Saving a note failed: \(error)")
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func saveText() async throws {
        let values = fieldValues
        // A mark or tag added from the menu meanwhile must survive the save.
        let tagsEdited = Self.normalized(tags) != Self.normalized(savedTags)
        let current = tagsEdited ? nil : try? await noteClient.fetch(note.id)
        let newTags = Self.normalized(current?.tags ?? tags).joined(separator: " ")

        var updatedNote = note
        updatedNote.flds = values.joined(separator: "\u{1f}")
        updatedNote.sfld = values.first ?? ""
        updatedNote.tags = " \(newTags) "

        if values != savedValues {
            do { try history.add(savedValues, of: note.id) } catch { Log.browse.error("Old version not kept: \(error)") }
        }
        try await noteClient.save(updatedNote)
        note = updatedNote
        savedValues = values
        savedTags = newTags
        tags = newTags
        store.apply(CollectionChanges(note: true))
        Task { await WordSpotlightController.shared.refresh() }
    }

    private func changeCards() async throws {
        guard newDeck != nil || afterSaving != .keepDate else { return }
        let cards = try await cardClient.cardIDsOfNotes([note.id])
        if let deck = newDeck {
            try await cardClient.change(.move(to: deck.id), cards)
            newDeck = nil
        }
        if let change = afterSaving.change {
            try await cardClient.change(change, cards)
            afterSaving = .keepDate
        }
        store.apply(CollectionChanges(card: true, studyQueues: true))
    }
}
