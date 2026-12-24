//
//  NoteEditorModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import OSLog
import AppCore
import AppShared
import AnkiBackend
import AnkiKit
import AnkiClients
import AnkiServices
import Dependencies
import SwiftUI

/// Field/tag state + load/save logic for editing an existing note. The View
/// owns the toolbar; the model owns notetype lookup, field unpacking, and the
/// note write so the form stays testable.
@Observable
@MainActor
final class NoteEditorModel {
    var fieldNames: [String] = []
    var fieldValues: [String] = []
    var tags: String = ""
    private(set) var isSaving = false
    var errorMessage: String?

    /// Whether the form differs from what the collection holds.
    var hasUnsavedChanges: Bool {
        fieldValues != savedValues || Self.normalized(tags) != Self.normalized(savedTags)
    }

    private var savedValues: [String] = []
    private var savedTags = ""

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService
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
            let notetype = try await backendOffload { try service.getNotetype(mid) }
            fieldNames = notetype.fieldNames
        } catch {
            Log.browse.error("Error loading notetype: \(error)")
        }

        fieldValues = note.flds
            .split(separator: "\u{1f}", omittingEmptySubsequences: false)
            .map(String.init)
        while fieldValues.count < fieldNames.count { fieldValues.append("") }
        tags = note.tags.trimmingCharacters(in: .whitespaces)
        savedValues = fieldValues
        savedTags = tags
    }

    /// Takes over a change made elsewhere, unless the person is mid-edit.
    func noteChanged(_ changed: NoteRecord) async {
        guard changed != note, !hasUnsavedChanges, !isSaving else { return }
        note = changed
        await loadNote()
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

        let values = fieldValues
        // A mark or tag added from the menu meanwhile must survive the save.
        let tagsEdited = Self.normalized(tags) != Self.normalized(savedTags)
        let current = tagsEdited ? nil : try? await noteClient.fetch(note.id)
        let newTags = Self.normalized(current?.tags ?? tags).joined(separator: " ")
        let newFlds = values.joined(separator: "\u{1f}")
        let newSfld = values.first ?? ""
        let newCsum = Int64(newSfld.hashValue & 0xFFFFFFFF)

        var updatedNote = note
        updatedNote.flds = newFlds
        updatedNote.sfld = newSfld
        updatedNote.csum = newCsum
        updatedNote.tags = " \(newTags) "

        do {
            try await noteClient.save(updatedNote)
            note = updatedNote
            savedValues = values
            savedTags = newTags
            tags = newTags
            store.apply(CollectionChanges(note: true))
            Task { await WordSpotlightController.shared.refresh() }
            return true
        } catch {
            Log.browse.error("Saving a note failed: \(error)")
            errorMessage = error.localizedDescription
            return false
        }
    }
}
