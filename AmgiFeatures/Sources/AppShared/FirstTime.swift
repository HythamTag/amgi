//
//  FirstTime.swift
//  AppShared
//

import AnkiClients
import AnkiKit
import Dependencies

/// About when a new card comes for the first time. Nothing is stored for a new
/// card but its place in the queue, so this goes through the queue as the
/// engine will: deck by deck, a few cards each day.
@MainActor
struct FirstTime {
    /// A deck in the queue, in the order of the engine.
    struct Line: Equatable, Sendable {
        /// Its own new cards, without those of the decks inside.
        var waiting: Int
        let perDay: Int
    }

    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var store

    /// Longer is no answer any more.
    nonisolated static let longest = 730

    /// Counted from today. `nil` when it can't be said: the order is by chance,
    /// or no new cards come.
    func day(of info: CardInfo) async throws -> Int? {
        guard let position = info.newPosition, info.homeDeck == nil else { return nil }
        let tree = try await store.tree()
        // People study the deck on top. Its limit is the one that counts.
        guard let top = tree.first(where: { info.deck == $0.fullName || info.deck.hasPrefix($0.fullName + "::") }) else { return nil }
        let options = try await deckClient.getDeckConfig(top.id).config
        let before = "is:new -is:suspended prop:pos<\(position)"
        switch options.newCardGatherPriority {
        case .lowestPosition:
            let first = try await cardClient.search("\(DeckSearch.term(top.fullName)) \(before)").count
            return Self.day(rank: first, in: [Line(waiting: .max, perDay: .max)], today: top.counts.newCount, perDay: options.newPerDay)
        case .deck:
            var lines: [Line] = []
            for deck in top.flattened() where !deck.isFiltered {
                let own = "\(DeckSearch.term(deck.name)) -\(DeckSearch.term(deck.name + "::*"))"
                let perDay = try await deckClient.getDeckConfig(deck.id).config.newPerDay
                guard deck.name != info.deck else {
                    let first = try await cardClient.search("\(own) \(before)").count
                    lines.append(Line(waiting: .max, perDay: perDay))
                    return Self.day(rank: first, in: lines, today: top.counts.newCount, perDay: options.newPerDay)
                }
                lines.append(Line(waiting: try await cardClient.search("\(own) is:new -is:suspended").count, perDay: perDay))
            }
            return nil
        default: return nil
        }
    }

    /// - Parameters:
    ///   - rank: how many cards of the last line come before the card.
    ///   - today: how many new cards still come today.
    nonisolated static func day(rank: Int, in lines: [Line], today: Int, perDay: Int) -> Int? {
        guard perDay > 0 || today > 0, !lines.isEmpty else { return nil }
        var lines = lines, shown = 0
        for day in 0..<longest {
            var room = day == 0 ? today : perDay
            for index in lines.indices {
                let count = min(lines[index].waiting, lines[index].perDay, room)
                room -= count
                if index == lines.count - 1 { shown += count } else { lines[index].waiting -= count }
            }
            if shown > rank { return day }
        }
        return nil
    }
}
