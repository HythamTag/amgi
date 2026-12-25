//
//  NoteFormTests.swift
//  BrowseFeatureTests
//

import AnkiClients
import AnkiKit
import AnkiServices
import AppShared
import Dependencies
import Foundation
import Testing
@testable import BrowseFeature

@Suite("Note forms")
@MainActor
struct NoteFormTests {
    private final class Box<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value
        init(_ value: Value) { stored = value }
        var value: Value {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    private func note(fields: String, tags: String) -> NoteRecord {
        NoteRecord(id: NoteID(1), guid: "g", mid: NotetypeID(1), mod: 1, tags: tags, flds: fields, sfld: "", csum: 0)
    }

    @Test func savingKeepsATagAddedMeanwhile() async {
        let saved = Box<NoteRecord?>(nil)
        let current = note(fields: "a\u{1f}b", tags: " old marked ")
        await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.notetypesService.getNotetype = { _ in throw CancellationError() }
            $0.noteClient.fetch = { _ in current }
            $0.cardClient.cardIDsOfNotes = { _ in [] }
            $0.noteClient.save = { saved.value = $0 }
        } operation: {
            let model = NoteEditorModel(note: note(fields: "a\u{1f}b", tags: " old "))
            await model.loadNote()
            #expect(!model.hasUnsavedChanges)

            model.fieldValues[1] = "changed"
            #expect(model.hasUnsavedChanges)
            #expect(await model.save())
            #expect(!model.hasUnsavedChanges)
        }
        #expect(saved.value?.flds == "a\u{1f}changed")
        #expect(saved.value?.tags == " old marked ")
    }

    @Test func aFailedSaveKeepsTheTextAndSaysSo() async {
        struct Boom: LocalizedError { var errorDescription: String? { "boom" } }
        await withDependencies {
            $0.notetypesService.getNotetype = { _ in throw CancellationError() }
            $0.noteClient.fetch = { _ in nil }
            $0.cardClient.cardIDsOfNotes = { _ in [] }
            $0.noteClient.save = { _ in throw Boom() }
        } operation: {
            let model = NoteEditorModel(note: note(fields: "a", tags: ""))
            await model.loadNote()
            model.fieldValues[0] = "b"
            #expect(await !model.save())
            #expect(model.errorMessage == "boom")
            #expect(model.fieldValues == ["b"])
            #expect(model.hasUnsavedChanges)
        }
    }

    // MARK: The new editor

    @Test func theOldVersionStaysAndComesBack() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.notetypesService.getNotetype = { _ in throw CancellationError() }
            $0.noteClient.fetch = { _ in nil }
            $0.noteClient.save = { _ in }
            $0.cardClient.cardIDsOfNotes = { _ in [] }
            $0.noteHistory = NoteHistory(folder: { folder })
        } operation: {
            let model = NoteEditorModel(note: note(fields: "old\u{1f}b", tags: ""))
            await model.loadNote()
            #expect(model.versions.isEmpty)
            model.fieldValues[0] = "new"
            #expect(await model.save())

            let again = NoteEditorModel(note: note(fields: "new\u{1f}b", tags: ""))
            await again.loadNote()
            #expect(again.versions.map(\.fields) == [["old", "b"]])
            let revision = again.revision
            again.goBack(to: again.versions[0])
            #expect(again.fieldValues == ["old", "b"] && again.hasUnsavedChanges)
            #expect(again.revision == revision + 1, "the page has to show the fields again")
        }
    }

    @Test func savingCanMoveTheCardsAndAskToday() async {
        let changes = Box<[CardChange]>([])
        let saves = Box(0)
        await withDependencies {
            $0.collectionStore = CollectionStore(profileID: { "test" })
            $0.notetypesService.getNotetype = { _ in throw CancellationError() }
            $0.noteClient.save = { _ in saves.value += 1 }
            $0.cardClient.cardIDsOfNotes = { _ in [CardID(7), CardID(8)] }
            $0.cardClient.info = { _ in CardInfo(deck: "A::B", added: .distantPast) }
            $0.cardClient.change = { change, cards in
                #expect(cards == [CardID(7), CardID(8)])
                changes.value.append(change)
            }
        } operation: {
            let model = NoteEditorModel(note: note(fields: "a", tags: ""))
            await model.loadNote()
            #expect(model.deckName == "A::B" && !model.hasUnsavedChanges)
            model.newDeck = DeckInfo(id: DeckID(5), name: "C")
            model.afterSaving = .today
            #expect(model.hasUnsavedChanges)
            #expect(await model.save())
            #expect(!model.hasUnsavedChanges)
        }
        #expect(changes.value == [.move(to: DeckID(5)), .setDueDate("0")])
        #expect(saves.value == 0, "the text did not change")
    }
}
