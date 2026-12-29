//
//  SyncMenuRow.swift
//  RootFeature
//

import AnkiSync
import AppCore
import AppShared
import Dependencies
import Foundation
import Sharing
import SwiftUI
import SyncFeature
import Theme

/// When the cards were synced last. A tap syncs them now. A view of its own,
/// so that a sync does not draw the whole window again.
struct SyncMenuRow: View {
    @Dependency(\.syncCoordinator) private var coordinator
    @Environment(\.startSync) private var startSync

    /// Without a server there is nothing to tap here. It is set up in the
    /// settings.
    @State private var hasServer = KeychainHelper.loadEndpoint() != nil
    @Shared(.syncMode) private var syncMode

    var body: some View {
        Group {
            if hasServer {
                SideMenuRow(title: title, symbol: "arrow.triangle.2.circlepath", id: "menu.sync") { startSync() }
                    .disabled(coordinator.isSyncing)
            }
        }
        // The settings write the server first, and then how to sync.
        .onChange(of: syncMode) { hasServer = KeychainHelper.loadEndpoint() != nil }
    }

    private var title: String {
        if coordinator.isSyncing { return L("Syncing…") }
        guard let last = coordinator.lastSuccessfulSync else { return L("Sync") }
        let isToday = Calendar.current.isDateInToday(last)
        return L("Synced \(last.formatted(date: isToday ? .omitted : .abbreviated, time: isToday ? .shortened : .omitted))")
    }
}
