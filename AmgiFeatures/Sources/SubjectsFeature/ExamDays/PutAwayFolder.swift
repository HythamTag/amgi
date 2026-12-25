//
//  PutAwayFolder.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import DecksFeature
import Dependencies
import Foundation
import Theme

extension SubjectFiles {
    /// The cards that came until the folder was put away.
    private func putAwayCards(of subject: Subject) -> URL { subject.url.appending(path: "put-away.json") }

    func savePutAway(_ cards: [CardID], of subject: Subject) throws {
        try JSONEncoder().encode(cards.map(\.rawValue)).write(to: putAwayCards(of: subject), options: .atomic)
    }

    func loadPutAway(of subject: Subject) -> [CardID] {
        guard let data = try? Data(contentsOf: putAwayCards(of: subject)) else { return [] }
        return ((try? JSONDecoder().decode([Int64].self, from: data)) ?? []).map { CardID($0) }
    }
}

extension FolderStore {
    /// The deck of a folder as it is now.
    func deck(of subject: Subject) async -> DeckInfo? {
        @Dependency(\.collectionStore) var collection
        let settings = settings(of: subject)
        return (try? await collection.tree()).flatMap { HomeNumbers.deck(of: settings, in: $0) }?.asDeckInfo
    }

    /// Its cards stop coming. Nothing is deleted.
    func putAway(_ subject: Subject) async {
        do {
            var hasCards = false
            if let deck = await deck(of: subject) {
                let cards = try await AfterExam().putAway(deck)
                hasCards = !cards.isEmpty
                try files.savePutAway(cards, of: subject)
            }
            change(subject) {
                $0.putAway = .now
                $0.lastExam = $0.examDate
            }
            note = Note(text: L("“\(subject.name)” is put away")) { [weak self] in
                self?.change(subject) {
                    $0.putAway = nil
                    $0.lastExam = nil
                }
                guard hasCards else { return }
                Task { [weak self] in
                    do { try await AfterExam().undoPutAway() } catch { self?.error = error.localizedDescription }
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func bringBack(_ subject: Subject) async {
        do {
            if let deck = await deck(of: subject) {
                try await AfterExam().bringBack(files.loadPutAway(of: subject), of: deck, free: plan.days.freeOffsets())
            }
            change(subject) { $0.putAway = nil }
            note = Note(text: L("“\(subject.name)” is back"))
        } catch {
            self.error = error.localizedDescription
        }
    }
}
