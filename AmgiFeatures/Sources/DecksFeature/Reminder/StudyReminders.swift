//
//  StudyReminders.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppCore
import AppShared
import Dependencies
package import Foundation
import OSLog
import UserNotifications

/// Plans the reminders of the next days with the cards as they are now. The
/// app does it again after every round.
@MainActor
package struct StudyReminders {
    @Dependency(\.notificationClient) private var notifications
    @Dependency(\.collectionStore) private var store
    @Dependency(\.statsClient) private var statsClient

    private static let ids = (0..<ReminderNote.days).map { "study.reminder.\($0)" }

    package init() {}

    /// Asks once; after that only the settings of the iPad can change it.
    package func askPermission() async -> Bool {
        await isAllowed() ? true : (try? await notifications.requestPermission()) ?? false
    }

    package func isAllowed() async -> Bool {
        let status = await notifications.authorizationStatus()
        return status == .authorized || status == .provisional
    }

    /// What the next reminders say.
    package func coming(_ reminder: StudyReminder, days: StudyDays, exams: [ReminderExam], now: Date = .now) async throws -> [ReminderNote] {
        let left = try await store.tree().reduce(DeckCounts.zero) { sum, deck in
            DeckCounts(
                newCount: sum.newCount + deck.counts.newCount, learnCount: sum.learnCount + deck.counts.learnCount,
                reviewCount: sum.reviewCount + deck.counts.reviewCount
            )
        }
        let due = try await statsClient.fetchGraphs("", 1).futureDue.futureDue
        return ReminderNote.coming(reminder, now: now, left: left, due: due, free: days.freeOffsets(), exams: exams)
    }

    package func plan(_ reminder: StudyReminder, days: StudyDays, exams: [ReminderExam], now: Date = .now) async {
        guard reminder.isOn, await isAllowed() else { return notifications.removeRequests(Self.ids) }
        do {
            let notes = try await coming(reminder, days: days, exams: exams, now: now)
            guard !Task.isCancelled else { return }
            notifications.removePendingRequests(Self.ids)
            for (id, note) in zip(Self.ids, notes) {
                try await notifications.addRequest(request(id, note))
            }
        } catch is CancellationError {
        } catch {
            // The old ones still come; the next round plans them again.
            Log.decks.error("Could not plan the reminders: \(error)")
        }
    }

    private func request(_ id: String, _ note: ReminderNote) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.text
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: note.date)
        return UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }
}
