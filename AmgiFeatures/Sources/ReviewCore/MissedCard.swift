//
//  MissedCard.swift
//  ReviewCore
//

public import AnkiKit

/// A card that was forgotten again and again. Mostly the card is the problem.
public struct MissedCard: Identifiable, Equatable, Sendable {
    public let id: CardID
    public let note: NoteRecord
    public let misses: Int
    /// The engine takes a card out of study when its deck asks for that.
    public let isPaused: Bool

    /// The engine speaks up at the limit, and then after every half of it. The
    /// first word comes at half of it, before a card is paused.
    static func isWorthALook(misses: Int, limit: Int) -> Bool {
        guard limit > 0, misses > 1 else { return false }
        let half = max((limit + 1) / 2, 1)
        return misses == half || (misses >= limit && (misses - limit) % half == 0)
    }
}
