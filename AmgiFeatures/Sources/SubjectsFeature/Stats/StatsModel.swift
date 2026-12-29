//
//  StatsModel.swift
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

/// Everything the first page of the statistics shows.
@Observable @MainActor
final class StatsModel {
    /// A folder with cards, and the way to its exam.
    struct Row: Identifiable, Equatable {
        let subject: Subject
        let deck: DeckInfo
        let exam: Date?
        let lectures: Int
        let progress: CardProgress
        /// `nil` when the deck does not learn for the exam.
        let outlook: ExamOutlook?
        let goal: GoalOutlook?

        var id: Subject.ID { subject.id }
    }

    private(set) var isLoaded = false
    private(set) var rows: [Row] = []
    private(set) var record = StudyRecord()
    private(set) var weak: [WeakPart] = []
    /// How many of 100 answers were right in the last 30 days.
    private(set) var right: Int?
    let coming = PlanNumbers()
    var error: String?

    @ObservationIgnored @Dependency(\.statsClient) private var statsClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.collectionStore) private var store
    @ObservationIgnored private let forecasts = DeckForecasts()

    var generation: Int { store.generation }

    func load(folders: [Subject], settings: [Subject.ID: SubjectSettings], days: StudyDays) async {
        do {
            let tree = try await store.tree()
            let all = try await statsClient.fetchGraphs("", 365)
            record = StudyRecord(all.reviews)
            let month = all.buttons.oneMonth
            right = month.answers == 0 ? nil : (month.answers - month.missed) * 100 / month.answers
            var rows: [Row] = []
            for subject in folders {
                guard let own = settings[subject.id], let deck = HomeNumbers.deck(of: own, in: tree)?.asDeckInfo else { continue }
                let counts = try await statsClient.fetchGraphs(DeckSearch.term(deck.name), 1).cardCounts
                let outlook = try await forecasts.outlook(of: deck, free: days.freeOffsets(), lectures: own.lectures)
                rows.append(Row(
                    subject: subject, deck: deck, exam: own.examDate, lectures: own.lectures?.left ?? 0,
                    progress: CardProgress(counts.includingInactive), outlook: outlook,
                    goal: try await forecasts.goal(of: deck, free: days.freeOffsets())
                ))
            }
            try Task.checkCancellation()
            self.rows = rows.sorted { HomeNumbers.order($0.exam, before: $1.exam) }
            isLoaded = true
            // The page is there already; these two take longer.
            await coming.load(folders: folders, settings: settings, days: days)
            weak = try await weakParts(of: tree)
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            isLoaded = true
        }
    }

    private func weakParts(of tree: [DeckTreeNode]) async throws -> [WeakPart] {
        var found: [WeakPart] = []
        for deck in tree.flattened() where !deck.isFiltered && tree.find(deck.id)?.children.isEmpty == true {
            let buttons = try await statsClient.fetchGraphs(DeckSearch.term(deck.name), 30).buttons.oneMonth
            try Task.checkCancellation()
            if let part = WeakPart(deck: deck, name: DeckInfo.title(of: deck.name), buttons: buttons) { found.append(part) }
        }
        return WeakPart.worst(found)
    }

    /// The cards of a part that are missed most.
    func study(_ part: WeakPart) async -> DeckID? {
        do { return try await round(try await AfterExam().weakest(of: part.deck), order: .weakest) } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    func round(_ cards: [CardID], order: StudyRound.Order = .made) async throws -> DeckID {
        let deck = try await deckClient.startRound(StudyRound(cards: cards, order: order))
        store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
        return deck
    }
}

/// One study day.
@Observable @MainActor
final class StudyDayModel {
    struct Part: Identifiable, Equatable {
        let name: String
        let cards: Int
        let missed: Int

        var id: String { name }
        var right: Int { cards == 0 ? 0 : (cards - missed) * 100 / cards }
    }

    private(set) var isLoaded = false
    private(set) var cards = 0
    /// Cards that got Again, Hard, Good and Easy at least once.
    private(set) var byAnswer = [0, 0, 0, 0]
    private(set) var parts: [Part] = []
    private(set) var missed: [CardID] = []
    /// The questions of some that were missed.
    private(set) var questions: [String] = []
    private(set) var error: String?

    static let shownQuestions = 5

    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient

    /// - Parameter day: counted from today, so never above zero.
    static func search(_ day: Int, answer: Int? = nil) -> String {
        "prop:rated=\(min(day, 0))" + (answer.map { ":\($0)" } ?? "")
    }

    func load(_ day: Int, rows: [StatsModel.Row]) async {
        do {
            let all = try await cardClient.search(Self.search(day))
            var byAnswer: [Int] = []
            for answer in 1...4 { byAnswer.append(try await cardClient.search(Self.search(day, answer: answer)).count) }
            let missed = try await cardClient.search(Self.search(day, answer: 1))
            var parts: [Part] = []
            for row in rows {
                let own = DeckSearch.term(row.deck.name) + " "
                let cards = try await cardClient.search(own + Self.search(day)).count
                guard cards > 0 else { continue }
                parts.append(Part(
                    name: row.subject.name, cards: cards, missed: try await cardClient.search(own + Self.search(day, answer: 1)).count
                ))
            }
            let notes = try await noteClient.searchAll(Self.search(day, answer: 1), Self.shownQuestions)
            try Task.checkCancellation()
            cards = all.count
            self.byAnswer = byAnswer
            self.missed = missed
            self.parts = parts
            questions = notes.map { SlideCard($0, lecture: nil).shownQuestion }
            isLoaded = true
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            isLoaded = true
        }
    }
}
