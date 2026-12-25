//
//  BrowseModel.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 22.06.2026.
//

import AppCore
import AppShared
import AnkiClients
import AnkiKit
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
    /// As they were added is as they were taught.
    var sortOrder: NoteSortOrder = .created
    /// The list in one piece, or by deck.
    var isGrouped = true
    /// Leaves out the decks inside of `activeDeck`.
    private let isDirect: Bool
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
    private var hasLoadedDecks = false
    private(set) var allTags: [String] = []
    private(set) var suspended: Set<NoteID> = []
    private(set) var flags: [NoteID: UInt32] = [:]
    private(set) var canUndo = false
    /// By deck; empty when the list is not grouped or has not been sorted into
    /// groups yet.
    private(set) var groups: [NoteGroup] = []
    /// The first groups are on their way; the list waits for them.
    private(set) var awaitsGroups = true
    /// What each quick filter would show; `nil` stands for "All".
    private(set) var counts: [BrowseCardState?: Int] = [:]
    private var due: Set<NoteID> = []
    /// Groups that are not as `opensGroups` says.
    private var switchedGroups: Set<DeckID> = []

    @ObservationIgnored private var summaries: [NoteID: NoteSummary] = [:]
    @ObservationIgnored private var searchedText = ""

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.tagClient) private var tagClient

    init() { isDirect = false }

    /// The cards that lie directly in one deck, in the order they were added.
    init(directlyIn deck: DeckInfo) {
        isDirect = true
        activeDeck = deck
        isGrouped = false
    }

    var isFiltered: Bool { activeDeck != nil || activeTag != nil || activeState != nil }

    /// Changes whenever the collection does.
    var generation: Int { store.generation }

    // MARK: - Loading

    /// Everything the screen shows besides the list itself: the filter
    /// choices and the flag and suspended marks.
    func loadContext() async {
        allDecks = (try? await deckClient.fetchAll()) ?? []
        hasLoadedDecks = true
        allTags = ((try? await tagClient.getAllTags()) ?? []).sorted()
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
            var results = try await noteClient.searchIDs(searchQuery, sortOrder)
            if sortOrder.putsNewLast {
                let new = Set(try await noteClient.searchIDs("(\(searchQuery.isEmpty ? "deck:*" : searchQuery)) is:new", .created))
                results = results.filter { !new.contains($0) } + results.filter(new.contains)
            }
            guard !Task.isCancelled else { return }
            searchFailed = false
            searchedText = text
            noteIDs = results
            // What is gone leaves its group at once; what is new follows.
            groups = NoteGroup.make(groups.map { ($0.deck, $0.noteIDs) }, order: results, due: due)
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

    /// Shows cards that are known already, without a search.
    func show(_ ids: [NoteID]) async {
        await loadMarks()
        guard !Task.isCancelled else { return }
        noteIDs = ids
        summaries.removeAll(keepingCapacity: true)
        revision += 1
    }

    // MARK: - Groups

    /// Everything the groups depend on besides the search itself.
    struct GroupKey: Hashable {
        let revision: Int
        let isGrouped: Bool
        let decks: [DeckID]?
    }

    var groupKey: GroupKey {
        GroupKey(revision: revision, isGrouped: isGrouped, decks: hasLoadedDecks ? allDecks.map(\.id) : nil)
    }

    /// Many cards open as a table of contents, a few as a list.
    private var opensGroups: Bool { noteIDs.count <= 40 || groups.count == 1 || !searchText.isEmpty }

    func isOpen(_ group: NoteGroup) -> Bool { opensGroups != switchedGroups.contains(group.id) }

    func toggle(_ group: NoteGroup) { switchedGroups.formSymmetricDifference([group.id]) }

    /// Sorts what was found into decks and counts the quick filters. Runs
    /// after the search, so that the list never waits for it.
    func loadGroups() async {
        guard revision > 0 else { return }
        let order = noteIDs
        do {
            let due = Set(try await noteClient.searchIDs(query(state: .due), .created))
            var counts: [BrowseCardState?: Int] = [.due: due.count]
            for state in [BrowseCardState.missed, .new] {
                counts[state] = try await noteClient.searchIDs(query(state: state), .created).count
            }
            counts[nil] = activeState == nil ? order.count : try await noteClient.searchIDs(query(state: nil), .created).count
            try Task.checkCancellation()
            self.counts = counts
            self.due = due

            guard isGrouped else {
                groups = []
                awaitsGroups = true
                return
            }
            // The decks load beside the search; this runs again after them.
            guard hasLoadedDecks else { return }
            var found: [(deck: DeckInfo, notes: [NoteID])] = []
            for deck in decksInList {
                let notes = try await noteClient.searchIDs(query(state: activeState, deck: deck.id), .created)
                try Task.checkCancellation()
                found.append((deck, notes))
            }
            groups = NoteGroup.make(found, order: order, due: due, rest: DeckInfo(id: DeckID(0), name: L("Other Decks")))
            awaitsGroups = false
        } catch {
            // Without groups the list is still complete.
            guard !Task.isCancelled else { return }
            Log.browse.error("Grouping failed: \(error)")
            groups = []
            awaitsGroups = false
        }
    }

    /// A filtered deck only borrows cards; they stand in their own deck.
    private var decksInList: [DeckInfo] {
        allDecks.filter { deck in
            guard !deck.isFiltered else { return false }
            guard let activeDeck else { return true }
            return deck.id == activeDeck.id || activeDeck.isFiltered || deck.name.hasPrefix(activeDeck.name + "::")
        }
    }

    // MARK: - Rows

    func status(of id: NoteID) async -> CardStatus? {
        guard let cards = try? await cardClient.fetchByNote(id) else { return nil }
        var infos: [CardInfo] = []
        for card in cards.prefix(10) {
            if let info = try? await cardClient.info(card.id) { infos.append(info) }
        }
        return CardStatus.first(of: infos)
    }

    func cachedSummary(for id: NoteID) -> NoteSummary? { summaries[id] }

    func summary(for id: NoteID) async -> NoteSummary? {
        if let cached = summaries[id] { return cached }
        guard let note = await note(id) else { return nil }
        let summary = NoteSummary(note)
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

    /// Puts the cards of these notes in a deck of their own for one study
    /// round. `nil` when that is not possible; `errorMessage` says why.
    func study(_ ids: Set<NoteID>) async -> DeckID? {
        do {
            let cards = try await cardClient.cardIDsOfNotes(Array(ids))
            let deck = try await deckClient.startRound(cards)
            store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
            return deck
        } catch {
            Log.browse.error("Studying \(ids.count) notes failed: \(error)")
            errorMessage = error.localizedDescription
            return nil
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

    /// The active filters in words, for the empty list.
    var filterSummary: String? {
        let parts = [activeState?.title, activeDeck?.name.replacing("::", with: " › "), activeTag].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// What the list shows, as a title.
    var listTitle: String { activeDeck.map { DeckInfo.title(of: $0.name) } ?? activeTag ?? activeState?.title ?? L("All Cards") }

    /// The cards in the order they are on screen.
    var shownIDs: [NoteID] { isGrouped && !groups.isEmpty ? groups.flatMap(\.noteIDs) : noteIDs }

    // MARK: - Query

    var searchQuery: String { query(state: activeState) }

    /// - Parameter deck: only cards that lie directly in this deck.
    private func query(state: BrowseCardState?, deck: DeckID? = nil) -> String {
        var parts: [String] = []
        if let activeDeck {
            parts.append(isDirect ? "did:\(activeDeck.id.rawValue)" : DeckSearch.term(activeDeck.name))
        }
        if let deck { parts.append("did:\(deck.rawValue)") }
        if let activeTag { parts.append(DeckSearch.tagTerm(activeTag)) }
        if let state { parts.append(state.query) }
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
    case due, missed, new, marked, flagged, suspended

    /// Always in sight, above the list.
    static let quick: [Self] = [.due, .missed, .new]

    var query: String {
        switch self {
        case .due: "is:due"
        case .missed: "prop:lapses>=\(CardStatus.manyMisses)"
        case .new: "is:new"
        case .marked: "tag:\(NoteMark.tag)"
        case .flagged: "-flag:0"
        case .suspended: "is:suspended"
        }
    }

    var title: String {
        switch self {
        case .due: L("Today")
        case .missed: L("Often Missed")
        case .new: L("New")
        case .marked: L("Marked")
        case .flagged: L("Flagged")
        case .suspended: L("Paused")
        }
    }

    var symbol: String {
        switch self {
        case .due: "clock"
        case .missed: "xmark.circle"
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
