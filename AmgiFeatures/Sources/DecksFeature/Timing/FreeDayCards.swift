//
//  FreeDayCards.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
package import AppCore
import AppShared
import Dependencies
import OSLog

/// Takes the cards off the free days, so that nothing waits after a holiday.
@MainActor
package struct FreeDayCards {
    @Dependency(\.cardClient) private var cardClient
    @Dependency(\.collectionStore) private var store

    /// Later free days get their turn when they are nearer: until then the
    /// answers of every day still change what is on them.
    private static let ahead = 1...21

    package init() {}

    /// Only what is on a free day now moves, so doing it again changes nothing.
    package func move(_ days: StudyDays, exams: [StudyDay], today: StudyDay = .today()) async {
        let free = days.freeOffsets(from: today), exams = exams.map { today.days(to: $0) }
        var hasChanged = false
        do {
            for day in Self.ahead where free.contains(day) {
                let targets = FreeDays.targets(for: day, free: free, exams: exams)
                guard let nearest = targets.first else { continue }
                // Cards that are still being learned have steps, not days. A
                // card that comes often must not wait three days longer.
                let on = "prop:due=\(day) is:review -is:learn -is:suspended -deck:filtered"
                let often = Set(try await cardClient.search("\(on) prop:ivl<7"))
                let all = try await cardClient.search(on)
                var groups: [Int: [CardID]] = often.isEmpty ? [:] : [nearest: all.filter(often.contains)]
                for (index, card) in all.filter({ !often.contains($0) }).enumerated() {
                    groups[targets[index % targets.count], default: []].append(card)
                }
                for (target, cards) in groups.sorted(by: { $0.key < $1.key }) where !cards.isEmpty {
                    try await cardClient.change(.setDueDate(String(target)), cards)
                    hasChanged = true
                }
            }
        } catch is CancellationError {
        } catch {
            // The cards are still there, only on the free day.
            Log.decks.error("Could not move the cards of a free day: \(error)")
        }
        if hasChanged { store.apply(CollectionChanges(card: true, studyQueues: true)) }
    }
}
