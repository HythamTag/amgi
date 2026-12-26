//
//  SyncCollectionIntent.swift
//  IntentsFeature
//
//  Created by Vladimir Gusev on 19.09.2026.
//

import AnkiKit
import SyncFeature
public import AppIntents
import Dependencies
import Foundation

/// "Sync Amgi" — a headless collection sync.
public struct SyncCollectionIntent: AppIntent {
    public init() {}

    public static let title: LocalizedStringResource = "Sync My Cards"
    public static let description = IntentDescription(
        "Brings your cards here and on your server together.",
        categoryName: "Cards"
    )
    public static let openAppWhenRun = false

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            _ = try await SyncIntentRunner.run()
        } catch {
            throw AmgiIntentError.syncFailed(error.localizedDescription)
        }
        return .result(dialog: "Synced.")
    }
}

enum SyncIntentRunner {
    static func run() async throws -> SyncSummary {
        @Dependency(\.syncCoordinator) var coordinator
        return try await coordinator.runShortcut()
    }
}
