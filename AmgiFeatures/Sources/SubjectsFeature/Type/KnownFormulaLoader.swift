//
//  KnownFormulaLoader.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import Dependencies
package import Foundation
package import Handwriting

/// Keeps the formulas of all cards at hand, and the words that no dictionary
/// has: what someone writes with the pen is often one of them.
@MainActor
package final class KnownFormulaLoader {
    @Dependency(\.noteClient) private var noteClient

    private var loaded: (profile: String, time: Date)?
    /// Words that no dictionary was asked for yet.
    private var open: [String] = []
    private var names: [String] = []
    private let store: KnownFormulaStore

    /// More notes than that would take too long.
    private static let most = 30_000

    package init(store: KnownFormulaStore = .shared) { self.store = store }

    /// All of them once an hour, and in between only what is new.
    package func refresh(now: Date = .now) async {
        let profile = ProfileScope.current()
        let isNew = loaded.map { $0.profile == profile && now.timeIntervalSince($0.time) < 3600 } ?? false
        guard let notes = try? await noteClient.searchAll(isNew ? "edited:2" : "deck:*", Self.most), !Task.isCancelled else { return }
        let fields = notes.map(\.flds), found = await Self.formulas(in: fields, old: isNew ? store.formulas : nil)
        guard !Task.isCancelled, ProfileScope.current() == profile else { return }
        store.set(found)
        if !isNew {
            loaded = (profile, now)
            (open, names) = (await Self.words(in: fields), [])
        }
        await findNames()
    }

    /// Every answer to a card is a change that stops this. The next time it
    /// goes on where it was.
    private func findNames() async {
        guard !open.isEmpty else { return }
        let isWord = KnownWords.check()
        while !open.isEmpty {
            guard !Task.isCancelled else { return }
            names += open.prefix(25).filter { !isWord($0) }
            open.removeFirst(min(25, open.count))
            // The dictionary only answers here, where the screen is drawn too.
            try? await Task.sleep(for: .milliseconds(5))
        }
        store.set(names: names)
    }

    /// Those of several notes, the most frequent first.
    @concurrent
    static func words(in notes: [String]) async -> [String] {
        var counts: [String: Int] = [:]
        for note in notes { for word in AnkiKit.CardText.words(in: note) { counts[word, default: 0] += 1 } }
        return counts.filter { $0.value >= 3 }.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(6000).map(\.key)
    }

    @concurrent
    private static func formulas(in notes: [String], old: KnownFormulas?) async -> KnownFormulas {
        var all = old ?? KnownFormulas(LearnedStore.shared.formulas)
        for note in notes { all.add(AnkiKit.CardText.formulas(in: note)) }
        return all
    }
}
