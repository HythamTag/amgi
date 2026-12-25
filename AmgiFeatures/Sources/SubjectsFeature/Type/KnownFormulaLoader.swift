//
//  KnownFormulaLoader.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
package import Foundation
package import Handwriting

/// Keeps the formulas of all cards at hand: what someone writes with the pen
/// is often one of them.
@MainActor
package final class KnownFormulaLoader {
    @Dependency(\.noteClient) private var noteClient

    private var loaded: (profile: String, time: Date)?
    private let store: KnownFormulaStore

    /// More notes than that would take too long.
    private static let most = 30_000

    package init(store: KnownFormulaStore = .shared) { self.store = store }

    /// All of them once an hour, and in between only what is new.
    package func refresh(now: Date = .now) async {
        let profile = ProfileScope.current()
        let isNew = loaded.map { $0.profile == profile && now.timeIntervalSince($0.time) < 3600 } ?? false
        guard let notes = try? await noteClient.searchAll(isNew ? "edited:2" : "deck:*", Self.most), !Task.isCancelled else { return }
        let found = await Self.formulas(in: notes.map(\.flds), old: isNew ? store.formulas : nil)
        guard !Task.isCancelled, ProfileScope.current() == profile else { return }
        store.set(found)
        if !isNew { loaded = (profile, now) }
    }

    @concurrent
    private static func formulas(in notes: [String], old: KnownFormulas?) async -> KnownFormulas {
        var all = old ?? KnownFormulas(LearnedStore.shared.formulas)
        for note in notes { all.add(AnkiKit.CardText.formulas(in: note)) }
        return all
    }
}
