//
//  StudyChoiceModel.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import Dependencies
import Foundation
import Observation
import Theme

/// Which cards of a deck someone wants to study now, whatever is planned for
/// today: a whole chapter, or only some of it.
@Observable @MainActor
final class StudyChoiceModel {
    enum Kind: CaseIterable {
        case all, new, wrong, unsure, marked

        var title: String {
            switch self {
            case .all: L("All cards")
            case .new: L("Only new ones")
            case .wrong: L("Only those I got wrong this month")
            case .unsure: L("Only those I don't know well yet")
            case .marked: L("Only marked ones")
            }
        }

        fileprivate var term: String? {
            switch self {
            case .all: nil
            case .new: "is:new"
            case .wrong: "rated:30:1"
            case .unsure: "-is:new prop:ivl<21"
            case .marked: "(-flag:0 or tag:marked)"
            }
        }
    }

    /// A chapter, or a part of one.
    struct Part: Identifiable, Equatable {
        let id: DeckID
        let title: String
        let name: String
    }

    static let limits = [20, 50, 100]

    let deck: DeckInfo
    private(set) var parts: [Part] = []
    /// Empty for the whole deck.
    private(set) var chosen: Set<DeckID> = []
    var kind = Kind.all
    private(set) var counts: [Kind: Int] = [:]
    /// `nil` for all of them.
    var limit: Int?
    var order = StudyRound.Order.made
    /// The answers change no dates.
    var onlyPractises = false
    private(set) var isWorking = false
    var error: String?

    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store

    init(deck: DeckInfo) { self.deck = deck }

    /// How many there will be.
    var count: Int { min(counts[kind] ?? 0, limit ?? .max) }

    // MARK: Which cards

    func loadParts() async {
        let children = (try? await store.tree())?.find(deck.id)?.children ?? []
        parts = children.filter { !$0.isFiltered }.map { Part(id: $0.id, title: $0.title, name: $0.fullName) }
    }

    /// The first tap takes one part alone, the next ones come to it. With all
    /// of them, or with none, it is the whole deck again.
    func toggle(_ part: Part) {
        chosen.formSymmetricDifference([part.id])
        if chosen.count == parts.count { chosen = [] }
    }

    func chooseEverything() { chosen = [] }

    /// Paused cards stay out, and so do those of another round.
    func search(_ kind: Kind) -> String {
        let decks = parts.filter { chosen.contains($0.id) }.map { DeckSearch.term($0.name) }
        let from = decks.isEmpty ? DeckSearch.term(deck.name) : decks.count == 1 ? decks[0] : "(\(decks.joined(separator: " or ")))"
        return [from, kind.term, "-is:suspended -is:buried -deck:filtered"].compactMap(\.self).joined(separator: " ")
    }

    func countAll() async {
        for kind in Kind.allCases {
            let found = try? await cardClient.search(search(kind)).count
            guard !Task.isCancelled else { return }
            counts[kind] = found ?? 0
        }
    }

    // MARK: Studying

    /// - Returns: the deck of the round.
    func start() async -> DeckID? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        do {
            var cards = try await cardClient.search(search(kind)), limit = limit
            if order == .weakest, let most = limit, most < cards.count {
                let known = try await cardClient.search("\(search(kind)) -is:new"), all = Set(known)
                // With too few known ones, new ones fill the round.
                if known.count < most { limit = nil }
                cards = known.count < most ? known + cards.filter { !all.contains($0) }.prefix(most - known.count) : known
            }
            guard !cards.isEmpty else { return nil }
            return try await deckClient.startRound(StudyRound(cards: cards, limit: limit, order: order, counts: !onlyPractises))
        } catch is CancellationError {
            return nil
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }
}
