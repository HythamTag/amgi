//
//  BrowseModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import AppCore
import AppShared
import AnkiClients
import AnkiBackend
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import Theme
import OSLog

/// Search, filter and mutation logic for the Browse screen.
///
/// The model holds the ids of every match in the engine's order; a row loads
/// its own note when it appears. That keeps the list complete and correctly
/// sorted at any size, and one row loading redraws only that row.
@Observable
@MainActor
final class BrowseModel {
    var searchText = ""
    var activeDeck: DeckInfo?
    var activeTag: String?
    var activeState: BrowseCardState?
    var sortOrder: NoteSortOrder = .modified
    /// Set when a change could not be applied.
    var errorMessage: String?

    private(set) var noteIDs: [NoteID] = []
    private(set) var isLoading = false
    /// True when the last search threw, so the empty state can say "search
    /// failed" rather than "no results".
    private(set) var searchFailed = false
    /// Bumped by every finished search, so rows on screen load their note again.
    private(set) var revision = 0

    private(set) var allDecks: [DeckInfo] = []
    private(set) var allTags: [String] = []
    private(set) var suspended: Set<NoteID> = []
    private(set) var flags: [NoteID: UInt32] = [:]
    private(set) var canUndo = false

    @ObservationIgnored private var notetypeNames: [NotetypeID: String] = [:]
    @ObservationIgnored private var summaries: [NoteID: NoteSummary] = [:]
    @ObservationIgnored private var searchedText = ""

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.tagClient) private var tagClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService

    var isFiltered: Bool { activeDeck != nil || activeTag != nil || activeState != nil }

    /// Changes whenever the collection does.
    var generation: Int { store.generation }

    // MARK: - Loading

    /// Everything the screen shows besides the list itself: the filter
    /// choices and the flag and suspended marks.
    func loadContext() async {
        allDecks = (try? await deckClient.fetchAll()) ?? []
        allTags = ((try? await tagClient.getAllTags()) ?? []).sorted()
        let notetypes = notetypesService
        if let pairs = try? await backendOffload({ try notetypes.getNotetypeNames() }) {
            notetypeNames = Dictionary(pairs.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        }
        await loadMarks()
    }

    private func loadMarks() async {
        suspended = Set((try? await noteClient.searchIDs("is:suspended", .created)) ?? [])
        var found: [NoteID: UInt32] = [:]
        for flag in CardFlag.all where flag != 0 {
            for id in (try? await noteClient.searchIDs("flag:\(flag)", .created)) ?? [] {
                found[id] = flag
            }
        }
        flags = found
        canUndo = (try? await cardClient.hasUndoableAction()) ?? false
    }

    /// Everything the list depends on. Drive `performSearch` from
    /// `.task(id: searchKey)` so a change cancels the search in flight instead
    /// of racing it.
    var searchKey: BrowseSearchKey {
        BrowseSearchKey(query: searchQuery, order: sortOrder, generation: generation)
    }

    /// Runs the current query, waiting for a pause in typing when the text changed.
    ///
    /// Both waits are cancellation points: driven from `.task(id:)`, a
    /// superseded call is cancelled either during the sleep (so it never hits
    /// the backend) or before it can write results.
    func performSearch(debounce: Duration = .milliseconds(250)) async {
        if searchText != searchedText, debounce > .zero {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
        }

        isLoading = true
        do {
            let text = searchText
            let results = try await noteClient.searchIDs(searchQuery, sortOrder)
            guard !Task.isCancelled else { return }
            searchFailed = false
            searchedText = text
            noteIDs = results
        } catch {
            guard !Task.isCancelled else { return }
            Log.browse.error("Search failed: \(error)")
            // An empty list on failure is indistinguishable from "no matches",
            // so record the difference for the empty state to read.
            searchFailed = true
            noteIDs = []
        }
        summaries.removeAll(keepingCapacity: true)
        revision += 1
        isLoading = false
    }

    // MARK: - Rows

    func cachedSummary(for id: NoteID) -> NoteSummary? { summaries[id] }

    func summary(for id: NoteID) async -> NoteSummary? {
        if let cached = summaries[id] { return cached }
        guard let note = await note(id) else { return nil }
        let summary = NoteSummary(note, notetypeName: notetypeNames[note.mid])
        summaries[id] = summary
        return summary
    }

    func note(_ id: NoteID) async -> NoteRecord? {
        try? await noteClient.fetch(id)
    }

    // MARK: - Changes

    func perform(_ action: NoteAction, on ids: Set<NoteID>) async {
        let notes = Array(ids)
        guard !notes.isEmpty else { return }
        do {
            switch action {
            case .delete:
                try await noteClient.deleteMany(notes)
            case .mark:
                try await tagClient.addTagToNotes(NoteMark.tag, notes)
            case .unmark:
                try await tagClient.removeTagFromNotes(NoteMark.tag, notes)
            case .cards(let change):
                let cards = try await cardClient.cardIDsOfNotes(notes)
                try await cardClient.change(change, cards)
            }
            store.apply(CollectionChanges(card: true, note: true, tag: true, studyQueues: true))
        } catch {
            Log.browse.error("Changing \(notes.count) notes failed: \(error)")
            errorMessage = error.localizedDescription
        }
    }

    func undo() async {
        do {
            try await cardClient.undoLast()
            store.invalidateAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// For the sheets that write to the collection themselves.
    func collectionChanged() {
        store.apply(CollectionChanges(card: true, note: true, tag: true))
    }

    func clearFilters() {
        activeDeck = nil
        activeTag = nil
        activeState = nil
    }

    /// The active filters in words, or `nil` when the list is unfiltered.
    var filterSummary: String? {
        let parts = [activeState?.title, activeDeck?.name.replacing("::", with: " › "), activeTag].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Query

    var searchQuery: String {
        var parts: [String] = []
        if let activeDeck { parts.append(DeckSearch.term(activeDeck.name)) }
        if let activeTag { parts.append(DeckSearch.tagTerm(activeTag)) }
        if let activeState { parts.append(activeState.query) }
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            // Without the parentheses, "a or b" would escape the filters.
            parts.append(parts.isEmpty ? text : "(\(text))")
        }
        return parts.joined(separator: " ")
    }
}

struct BrowseSearchKey: Hashable {
    let query: String
    let order: NoteSortOrder
    let generation: Int
}

/// The study states a person can narrow the list to.
enum BrowseCardState: String, CaseIterable {
    case due, new, marked, flagged, suspended

    var query: String {
        switch self {
        case .due: "is:due"
        case .new: "is:new"
        case .marked: "tag:\(NoteMark.tag)"
        case .flagged: "-flag:0"
        case .suspended: "is:suspended"
        }
    }

    var title: String {
        switch self {
        case .due: L("Due")
        case .new: L("New")
        case .marked: L("Marked")
        case .flagged: L("Flagged")
        case .suspended: L("Suspended")
        }
    }

    var symbol: String {
        switch self {
        case .due: "clock"
        case .new: "sparkles"
        case .marked: "star"
        case .flagged: "flag"
        case .suspended: "pause.circle"
        }
    }
}

enum NoteAction: Hashable {
    case cards(CardChange)
    case mark
    case unmark
    case delete
}
