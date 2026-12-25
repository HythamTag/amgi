//
//  NotificationClient.swift
//  AppShared
//

public import Dependencies
import DependenciesMacros
package import UserNotifications

/// The notifications of the system, for the word of the day and the reminder
/// to study.
@DependencyClient
package struct NotificationClient: Sendable {
    package var authorizationStatus: @MainActor @Sendable () async -> UNAuthorizationStatus = { .notDetermined }
    package var requestPermission: @MainActor @Sendable () async throws -> Bool
    /// Pending and delivered: used when reminders are off or the profile changed.
    package var removeRequests: @MainActor @Sendable (_ identifiers: [String]) -> Void
    package var removePendingRequests: @MainActor @Sendable (_ identifiers: [String]) -> Void
    package var addRequest: @MainActor @Sendable (_ request: UNNotificationRequest) async throws -> Void
}

extension NotificationClient: DependencyKey {
    package static let liveValue = Self(
        authorizationStatus: { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus },
        requestPermission: { try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) },
        removeRequests: { identifiers in
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            center.removeDeliveredNotifications(withIdentifiers: identifiers)
        },
        removePendingRequests: { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: $0) },
        addRequest: { try await UNUserNotificationCenter.current().add($0) }
    )

    package static let testValue = Self(
        authorizationStatus: { .denied }, requestPermission: { false },
        removeRequests: { _ in }, removePendingRequests: { _ in }, addRequest: { _ in }
    )
}

extension DependencyValues {
    package var notificationClient: NotificationClient {
        get { self[NotificationClient.self] }
        set { self[NotificationClient.self] = newValue }
    }
}
