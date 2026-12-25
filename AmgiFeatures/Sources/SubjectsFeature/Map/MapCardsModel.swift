//
//  MapCardsModel.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation
import UIKit

/// Many boxes become cards at once. The list shows them before.
@Observable @MainActor
final class MapCardsModel {
    /// Boxes with something in them.
    let boxes: [MapDraft]
    /// Boxes that only hold others: their names are the answer.
    let lists: [MapDraft]
    var picked: Set<UUID>
    var deck: DeckInfo?
    private(set) var hasLoaded = false
    private(set) var isSaving = false
    var error: String?

    /// By box, also when something went wrong after some of them.
    private(set) var saved: [UUID: SavedCard] = [:]

    private let folder: URL
    @ObservationIgnored private let preferredDeck: DeckID?
    @ObservationIgnored private let saver = CardSaver()
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    init(_ drafts: [MapDraft], deckID: DeckID?, folder: URL) {
        boxes = drafts.filter { !$0.isList }
        lists = drafts.filter(\.isList)
        // A list of names is a good question only sometimes.
        picked = Set(boxes.isEmpty ? lists.map(\.id) : boxes.map(\.id))
        preferredDeck = deckID
        self.folder = folder
    }

    var count: Int { picked.count }
    var canSave: Bool { hasLoaded && !isSaving && deck != nil && !picked.isEmpty }

    func toggle(_ id: UUID) {
        if picked.remove(id) == nil { picked.insert(id) }
    }

    func load() async {
        guard !hasLoaded else { return }
        let decks = ((try? await deckClient.fetchAll()) ?? []).filter { !$0.isFiltered }
        deck = decks.first { $0.id == preferredDeck } ?? (decks.count == 1 ? decks.first : nil)
        hasLoaded = true
    }

    /// Whether all of them are in the collection now. Those that are stay
    /// there when a later one fails.
    func save() async -> Bool {
        guard canSave, let deck else { return false }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            for draft in boxes + lists where picked.contains(draft.id) && saved[draft.id] == nil {
                saved[draft.id] = try await saver.add(sides(of: draft), to: deck.id)
            }
        } catch {
            self.error = error.localizedDescription
        }
        if !saved.isEmpty { store.apply(CollectionChanges(card: true, note: true, studyQueues: true)) }
        return error == nil
    }

    private func sides(of draft: MapDraft) -> [CardSide] {
        // A name that is still handwriting asks as a picture.
        let name = draft.question.isEmpty ? draft.box.written.flatMap { WritingPictures.shared.picture(at: folder.appending(path: $0), pixels: 3) } : nil
        let picture = draft.isList ? nil : draft.box.picture(folder: folder)
        return [CardSide(text: draft.question, picture: name?.onWhite().pngData()), CardSide(text: draft.words, picture: picture?.pngData())]
    }
}
