//
//  CardWriter.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import DependenciesMacros
import Foundation
import Theme

/// Puts a card with a question and an answer into the collection.
@DependencyClient
struct CardWriter: Sendable {
    /// `fields` is the question and the answer, both as HTML.
    var add: @Sendable (_ fields: [String], _ deck: DeckID) async throws -> NoteID
}

enum CardWriterError: LocalizedError {
    case noNoteType

    var errorDescription: String? {
        switch self {
        case .noNoteType: L("There is no card type with just a question and an answer. Add the card type “Basic” in Settings first.")
        }
    }
}

extension CardWriter: DependencyKey {
    static let liveValue = CardWriter(add: { fields, deck in
        @Dependency(\.notesService) var notes
        @Dependency(\.notetypesService) var types
        return try await backendOffload { [notes, types] in
            var best: (rank: Int, id: NotetypeID)?
            for entry in try types.getNotetypeNames() {
                let count = try types.getNotetype(entry.id).fieldNames.count
                guard let rank = CardText.rank(name: entry.name, fieldCount: count) else { continue }
                if rank < best?.rank ?? .max { best = (rank, entry.id) }
            }
            guard let best else { throw CardWriterError.noNoteType }
            var note = try notes.newNote(best.id)
            note.fields = fields
            return try notes.addNote(note, deck)
        }
    })

    static let testValue = CardWriter()
}

/// A card that is in the collection now, with the pictures it brought along.
struct SavedCard: Equatable, Sendable {
    let note: NoteID
    let pictures: [String]
}

/// Writes both sides with their pictures.
@MainActor
struct CardSaver {
    @Dependency(\.mediaClient) private var mediaClient
    @Dependency(\.cardWriter) private var cardWriter
    @Dependency(\.noteClient) private var noteClient

    func add(_ sides: [CardSide], to deck: DeckID) async throws -> SavedCard {
        var written: [String] = [], fields: [String] = []
        do {
            for side in sides {
                var name: String?
                if let picture = side.picture {
                    let new = CardText.newPictureName()
                    try await mediaClient.save(picture, new)
                    written.append(new)
                    name = new
                }
                fields.append(CardText.field(text: side.text, pictureName: name, richHTML: side.richHTML))
            }
            return SavedCard(note: try await cardWriter.add(fields, deck), pictures: written)
        } catch {
            await drop(written)
            throw error
        }
    }

    func takeBack(_ cards: [SavedCard]) async throws {
        try await noteClient.deleteMany(cards.map(\.note))
        await drop(cards.flatMap(\.pictures))
    }

    /// These names are new, so only pictures of these cards can go.
    private func drop(_ pictures: [String]) async {
        for name in pictures { try? await mediaClient.delete(name) }
    }
}

extension DependencyValues {
    var cardWriter: CardWriter {
        get { self[CardWriter.self] }
        set { self[CardWriter.self] = newValue }
    }
}
