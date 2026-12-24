//
//  TagsModel.swift
//  BrowseFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Theme

/// The collection's tags and the changes that affect every note at once.
@Observable
@MainActor
final class TagsModel {
    private(set) var tags: [String]?
    private(set) var isWorking = false
    var errorMessage: String?
    /// How many tags the last clean-up removed.
    var cleanupCount: Int?

    @ObservationIgnored @Dependency(\.tagClient) private var tagClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    func load() async {
        do {
            tags = try await tagClient.getAllTags().sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        } catch {
            tags = tags ?? []
            errorMessage = error.localizedDescription
        }
    }

    func rename(_ tag: String, to newName: String) async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != tag else { return }
        await change { try await $0.renameTag(tag, name) }
    }

    func delete(_ tag: String) async {
        await change { try await $0.removeTag(tag) }
    }

    func clearUnused() async {
        await change { [self] in
            let count = try await $0.clearUnusedTags()
            cleanupCount = count
        }
    }

    private func change(_ body: @MainActor (TagClient) async throws -> Void) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await body(tagClient)
            store.apply(CollectionChanges(note: true, tag: true))
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }
}
