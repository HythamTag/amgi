//
//  BatchTagModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 26.06.2026.
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation

/// Tag listing + batch-apply I/O for the browse multi-select tag sheet. Owns
/// the `tagClient` dependency, the known-tags list, and the apply-in-flight
/// flag so the view carries no `@Dependency`; the per-tag checkbox selection
/// and the new-tag draft stay on the view.
@Observable
@MainActor
final class BatchTagModel {
    var allTags: [String] = []
    private(set) var isApplying = false
    var errorMessage: String?

    @ObservationIgnored @Dependency(\.tagClient) private var tagClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    func loadTags() async {
        if let tags = try? await tagClient.getAllTags() {
            allTags = tags.sorted()
        }
    }

    /// Adds the tags to every note. Returns whether all of them were added.
    func apply(noteIDs: Set<NoteID>, tags: Set<String>) async -> Bool {
        isApplying = true
        defer {
            isApplying = false
            store.apply(CollectionChanges(note: true, tag: true))
        }
        do {
            for tag in tags.sorted() {
                try await tagClient.addTagToNotes(tag, Array(noteIDs))
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
