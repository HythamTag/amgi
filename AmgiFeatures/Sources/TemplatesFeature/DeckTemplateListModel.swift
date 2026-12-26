//
//  DeckTemplateListModel.swift
//  TemplatesFeature
//
//  Created by Vladimir Gusev on 23.06.2026.
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Theme

/// Loads, renames and deletes notetypes for the card-templates screen.
@Observable
@MainActor
final class DeckTemplateListModel {
    var entries: [NotetypeNameId] = []
    var isLoading = true
    var loadError: String?
    /// The reason a rename or delete failed.
    var actionError: String?

    @ObservationIgnored @Dependency(\.notetypesClient) private var notetypesClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    func loadTemplates() async {
        defer { isLoading = false }
        do {
            entries = sortDeckTemplateEntries(try await notetypesClient.listAll())
            loadError = nil
        } catch {
            entries = []
            loadError = error.localizedDescription
        }
    }

    func rename(_ target: NotetypeNameId, to newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != target.name else { return }

        do {
            var notetype: Notetype = try await notetypesClient.get(target.id)
            notetype.name = trimmed
            try await notetypesClient.update(notetype)
            await loadTemplates()
        } catch {
            actionError = L("The name was not changed: \(error.localizedDescription)")
        }
    }

    func delete(_ target: NotetypeNameId) async {
        do {
            try await notetypesClient.remove(target.id)
            // Its notes and cards are gone too.
            store.invalidateAll()
            await loadTemplates()
        } catch {
            actionError = L("It was not deleted: \(error.localizedDescription)")
        }
    }
}
