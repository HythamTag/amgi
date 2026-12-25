//
//  CardClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CardClient: Sendable {
    public var fetchDue: @Sendable (_ deckId: DeckID) async throws -> [CardRecord]
    public var fetchByNote: @Sendable (_ noteId: NoteID) async throws -> [CardRecord]
    public var cardIDsOfNotes: @Sendable (_ noteIds: [NoteID]) async throws -> [CardID]
    /// The cards that match a search in the engine's search language.
    public var search: @Sendable (_ query: String) async throws -> [CardID]
    /// Applies one change to all the cards in a single step, so one undo
    /// takes all of it back.
    public var change: @Sendable (_ change: CardChange, _ cardIds: [CardID]) async throws -> Void
    public var suspend: @Sendable (_ cardId: CardID) async throws -> Void
    public var bury: @Sendable (_ cardId: CardID) async throws -> Void
    public var flag: @Sendable (_ cardId: CardID, _ value: UInt32) async throws -> Void
    public var resetToNew: @Sendable (_ cardId: CardID) async throws -> Void
    public var setDueDate: @Sendable (_ cardId: CardID, _ days: String) async throws -> Void
    public var undoLast: @Sendable () async throws -> Void
    public var info: @Sendable (_ cardId: CardID) async throws -> CardInfo
    public var getCardFlags: @Sendable (_ cardId: CardID) async throws -> UInt32
    public var hasUndoableAction: @Sendable () async throws -> Bool
    public var removeCards: @Sendable (_ cardIds: [CardID]) async throws -> Void
}

/// A change that applies to any number of cards.
public enum CardChange: Sendable, Hashable {
    case suspend
    case unsuspend
    case bury
    /// Makes the cards new again. Their answers stay in the statistics.
    /// Suspended cards come back.
    case forget(keepOrder: Bool = false, forgetMisses: Bool = false)
    case setDueDate(String)
    case flag(UInt32)
    case move(to: DeckID)
}

extension CardClient: TestDependencyKey {
    public static let testValue = CardClient()
}

extension DependencyValues {
    public var cardClient: CardClient {
        get { self[CardClient.self] }
        set { self[CardClient.self] = newValue }
    }
}
