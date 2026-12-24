//
//  TemplateEditorModel.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 27.06.2026.
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation

/// Notetype loading/saving for the template editor. Owns the notetypes +
/// note clients, the editable `Notetype`, the selected template index, and
/// the load/save state so the view carries no `@Dependency`.
@Observable
@MainActor
final class TemplateEditorModel {
    var notetype: Notetype = .init()
    var selectedTemplateIndex = 0
    var isLoading = true
    var isSaving = false
    /// Only for loading: the editor makes way for this message, and a failed
    /// save must not take the text away.
    var loadError: String?
    var originalNotetype: Notetype?

    @ObservationIgnored @Dependency(\.notetypesClient) private var notetypesClient
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    var hasUnsavedChanges: Bool {
        guard let originalNotetype else { return false }
        return originalNotetype != notetype
    }

    func loadNotetype(notetypeId: NotetypeID, preferred: Int? = nil) async {
        isLoading = true
        defer { isLoading = false }

        do {
            notetype = try await notetypesClient.get(notetypeId)
            originalNotetype = notetype
            normalizeTemplateIndex(preferred: preferred)
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    /// Persists the edited notetype and runs `onSaved`. Returns the reason if
    /// that failed.
    func saveTemplate(onSaved: (@Sendable () async -> Void)?) async -> String? {
        isSaving = true
        defer { isSaving = false }

        do {
            try await notetypesClient.update(notetype)
            originalNotetype = notetype
            // A changed front can create cards.
            store.invalidateAll()
            await onSaved?()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var template: Notetype.Template? {
        notetype.templates.indices.contains(selectedTemplateIndex) ? notetype.templates[selectedTemplateIndex] : nil
    }

    func source(of tab: TemplateEditorTab) -> String {
        switch tab {
        case .front: template?.config.qFormat ?? ""
        case .back: template?.config.aFormat ?? ""
        case .css: notetype.config.css
        }
    }

    func setSource(_ source: String, of tab: TemplateEditorTab) {
        guard template != nil else { return }
        switch tab {
        case .front: notetype.templates[selectedTemplateIndex].config.qFormat = source
        case .back: notetype.templates[selectedTemplateIndex].config.aFormat = source
        case .css: notetype.config.css = source
        }
    }

    func loadSampleFields(notetypeId: NotetypeID, previewNoteId: NoteID?) async throws -> [String] {
        let noteClient = self.noteClient
        let fieldCount = notetype.fields.count
        return try await Task.detached(priority: .userInitiated) {
            if let previewNoteId,
               let currentNote = try await noteClient.fetch(previewNoteId) {
                return buildSampleFields(from: currentNote)
            }
            if let sampleNote = try await noteClient.search("mid:\(notetypeId.rawValue)", 1).first {
                return buildSampleFields(from: sampleNote)
            }
            return makeEmptySampleFields(fieldCount: fieldCount)
        }.value
    }

    private func normalizeTemplateIndex(preferred: Int? = nil) {
        guard !notetype.templates.isEmpty else {
            selectedTemplateIndex = 0
            return
        }
        if let preferred, notetype.templates.indices.contains(preferred) {
            selectedTemplateIndex = preferred
            return
        }
        if !notetype.templates.indices.contains(selectedTemplateIndex) {
            selectedTemplateIndex = 0
        }
    }
}
