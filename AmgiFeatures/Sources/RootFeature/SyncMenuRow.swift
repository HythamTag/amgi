//
//  SyncMenuRow.swift
//  RootFeature
//

import AppShared
import Dependencies
import Foundation
import SwiftUI
import SyncFeature
import Theme

/// When the cards were synced last. A tap syncs them now. A view of its own,
/// so that a sync does not draw the whole window again.
struct SyncMenuRow: View {
    @Dependency(\.syncCoordinator) private var coordinator
    @Environment(\.startSync) private var startSync

    var body: some View {
        SideMenuRow(title: title, symbol: "arrow.triangle.2.circlepath", id: "menu.sync") { startSync() }
            .disabled(coordinator.isSyncing)
    }

    private var title: String {
        if coordinator.isSyncing { return L("Syncing…") }
        guard let last = coordinator.lastSuccessfulSync else { return L("Sync") }
        let isToday = Calendar.current.isDateInToday(last)
        return L("Synced \(last.formatted(date: isToday ? .omitted : .abbreviated, time: isToday ? .shortened : .omitted))")
    }
}
