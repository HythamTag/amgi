//
//  SyncCoordinatorTypes.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 02.05.2026.
//

import Foundation
import Theme

struct SyncLogEntry: Identifiable, Sendable, Equatable {
    let id: UUID
    let timestamp: Date
    let message: String
    let level: Level

    enum Level: String, Sendable {
        case info
        case warning
        case error
    }

    init(id: UUID = UUID(), timestamp: Date = .now, message: String, level: Level = .info) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.level = level
    }
}

struct SyncFullSyncRequirement: Sendable, Equatable {
    let reason: String

    /// True when the local collection appears empty — UI may default to download.
    let localIsEmpty: Bool
}

extension SyncFullSyncRequirement {
    static let diverged = SyncFullSyncRequirement(
        reason: L("The cards on this device and on the server have both changed. Choose what to keep. \u{201C}Keep Both\u{201D} is the safest."),
        localIsEmpty: false
    )

    static let serverEmpty = SyncFullSyncRequirement(
        reason: L("There are no cards on the server. \u{201C}Keep Both\u{201D} and \u{201C}Use This Device's Cards\u{201D} keep yours. \u{201C}Use the Server's Cards\u{201D} would delete them."),
        localIsEmpty: false
    )
}
