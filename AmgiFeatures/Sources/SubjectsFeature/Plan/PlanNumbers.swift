//
//  PlanNumbers.swift
//  SubjectsFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import DecksFeature
import Dependencies
import Foundation
import Observation

/// The cards of the next days, by folder.
@Observable @MainActor
final class PlanNumbers {
    struct Row: Identifiable, Equatable, Sendable {
        let id: DeckID
        let name: String
        /// `nil` for decks that are in no folder.
        let folder: Subject.ID?
        let forecast: DeckForecast
    }

    /// Long enough for the exams of a term.
    static let length = 200

    private(set) var hasLoaded = false
    private(set) var error: String?
    private(set) var rows: [Row] = []
    private(set) var secondsPerCard: Double?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private let forecasts = DeckForecasts()

    var generation: Int { store.generation }

    func load(folders: [Subject], settings: [Subject.ID: SubjectSettings], days: StudyDays, today: StudyDay = .today()) async {
        do {
            let tree = try await store.tree()
            let decks = folders.compactMap { folder in
                settings[folder.id].flatMap { HomeNumbers.deck(of: $0, in: tree) }.map { deck in
                    (id: folder.id, name: folder.name, exam: settings[folder.id]?.examDate, deck: deck)
                }
            }
            let parts = HomeNumbers.parts(folders: decks, in: tree)
            let exams = decks.compactMap(\.exam).map { today.days(to: StudyDay($0)) }
            let free = days.freeOffsets(from: today)
            var rows: [Row] = []
            for part in parts.folders.map({ (name: $0.name, folder: Optional($0.id), deck: $0.deck) })
                + parts.rest.map({ (name: $0.name, folder: nil, deck: $0) }) {
                let found = try await forecasts.forecast(
                    of: part.deck.asDeckInfo, days: Self.length, free: free, exams: exams,
                    lectures: part.folder.flatMap { settings[$0]?.lectures }
                )
                // For today the engine knows what is left.
                var cards = found.cards
                if !cards.isEmpty { cards[0] = part.deck.counts.total }
                guard part.folder != nil || cards.contains(where: { $0 > 0 }) else { continue }
                rows.append(Row(
                    id: part.deck.id, name: part.name, folder: part.folder,
                    forecast: DeckForecast(cards: cards, waiting: found.waiting, lastNewDay: found.lastNewDay)
                ))
            }
            self.rows = rows
            error = nil
            hasLoaded = true
            if let graphs = try? await statsClient.fetchGraphs("", 30), !Task.isCancelled {
                secondsPerCard = HomeNumbers.secondsPerCard(graphs.reviews)
            }
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            hasLoaded = true
        }
    }

    // MARK: One day

    /// Days are counted from today. `nil` when it is too far away to say.
    func cards(on day: Int) -> Int? {
        guard hasLoaded, (0..<Self.length).contains(day) else { return nil }
        return rows.reduce(0) { $0 + ($1.forecast.cards.indices.contains(day) ? $1.forecast.cards[day] : 0) }
    }

    func minutes(on day: Int) -> Int? {
        guard let secondsPerCard, let cards = cards(on: day) else { return nil }
        return cards == 0 ? 0 : max(1, Int((Double(cards) * secondsPerCard / 60).rounded()))
    }

    /// Whose cards they are, most first.
    func parts(on day: Int) -> [(row: Row, cards: Int)] {
        rows.compactMap { row in
            guard row.forecast.cards.indices.contains(day), row.forecast.cards[day] > 0 else { return nil }
            return (row, row.forecast.cards[day])
        }
        .sorted { $0.cards > $1.cards }
    }
}
