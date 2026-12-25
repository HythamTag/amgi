//
//  ExamCards.swift
//  SubjectsFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Foundation
import Theme

/// Makes an exam from the cards of a folder, and shows them again.
struct ExamCards: Sendable {
    /// What someone chose for a new exam.
    struct Wishes: Equatable, Sendable {
        var minutes = 60
        var count = 12
        /// `nil` means all of them.
        var topics: Set<String>?
        var prefersWeak = true
    }

    /// One part of the folder's deck that can be asked about.
    struct Topic: Identifiable, Equatable, Sendable {
        let name: String
        let query: String

        var id: String { query }
    }

    @Dependency(\.noteClient) private var noteClient
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.cardRenderingService) private var rendering

    /// The decks inside, or the deck itself when there are none. A single one
    /// inside says nothing, so its own parts take its place.
    static func topics(of deck: DeckTreeNode) -> [Topic] {
        // "Robotics" can hold a deck with the name "Robotics" too.
        var seen: Set<String> = []
        return parts(of: deck).map { topic in
            var name = topic.name
            if seen.contains(name) { name = L("\(name), the rest") }
            var number = 2
            while !seen.insert(name).inserted {
                name = "\(topic.name) \(number)"
                number += 1
            }
            return Topic(name: name, query: topic.query)
        }
    }

    private static func parts(of deck: DeckTreeNode) -> [Topic] {
        guard !deck.children.isEmpty else { return [Topic(name: DeckInfo.title(of: deck.fullName), query: DeckSearch.term(deck.fullName))] }
        let own = Topic(name: DeckInfo.title(of: deck.fullName), query: "\(DeckSearch.term(deck.fullName)) -\(DeckSearch.term(deck.fullName + "::").dropLast())*\"")
        if deck.children.count == 1 { return parts(of: deck.children[0]) + [own] }
        return deck.children.filter { !$0.isFiltered }.map { Topic(name: DeckInfo.title(of: $0.fullName), query: DeckSearch.term($0.fullName)) } + [own]
    }

    /// Those that can be asked: not put aside, and not empty.
    func pools(_ topics: [Topic]) async throws -> [ExamMaker.Pool] {
        var pools: [ExamMaker.Pool] = []
        for topic in topics {
            let base = "\(topic.query) -is:suspended"
            let seen = try await noteClient.searchIDs("\(base) -is:new", .created).map(\.rawValue)
            let new = try await noteClient.searchIDs("\(base) is:new", .created).map(\.rawValue)
            guard !seen.isEmpty || !new.isEmpty else { continue }
            let weak = seen.isEmpty ? [] : try await noteClient.searchIDs("\(base) -is:new (rated:30:1 or prop:lapses>2)", .created).map(\.rawValue)
            let known = Set(seen)
            pools.append(ExamMaker.Pool(topic: topic.name, seen: seen, weak: Set(weak), new: new.filter { !known.contains($0) }))
            try Task.checkCancellation()
        }
        return pools
    }

    func exam(_ wishes: Wishes, from pools: [ExamMaker.Pool]) async throws -> ExamTry {
        var random = SystemRandomNumberGenerator()
        let used = pools.filter { wishes.topics?.contains($0.topic) ?? true }
        let chosen = ExamMaker.choose(wishes.count, from: used, prefersWeak: wishes.prefersWeak, using: &random)
        var cards: [SlideCard] = []
        for choice in chosen {
            guard let note = try await noteClient.fetch(NoteID(choice.note)) else { continue }
            cards.append(SlideCard(note, lecture: nil))
        }
        let topics = Dictionary(chosen.map { ($0.note, $0.topic) }, uniquingKeysWith: { first, _ in first })
        // About one point for one minute, as in most real exams.
        let points = ExamMaker.points(cards.map { ExamMaker.weight(answer: $0.answer) }, total: wishes.minutes)
        let questions = zip(cards, points).map { card, points in
            ExamTry.Question(title: String(card.shownQuestion.prefix(120)), points: points, note: card.id.rawValue, topic: topics[card.id.rawValue])
        }
        return ExamTry(minutes: wishes.minutes, questions: questions)
    }

    /// As it looks in study. `nil` when the card was deleted since.
    func card(of note: Int64) async -> RenderedCard? {
        guard let card = try? await cardClient.fetchByNote(NoteID(note)).min(by: { $0.ord < $1.ord }) else { return nil }
        let service = rendering, id = card.id
        return try? await backendOffload { try service.renderCard(id) }
    }
}
