//
//  SyncSheet.swift
//  SyncFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import UI
import SwiftUI
import Theme
import AppCore
import AnkiKit
import AnkiClients
import AnkiSync
import Dependencies


/// The distinct render states of the sync sheet. Lifted out of the view so
/// `SyncSheetContent` is a pure function of it and each `#Preview` varies
/// one argument.
enum SyncSheetState {
    case idle
    case syncing(String)
    case success(SyncSummary)
    case error(String)
    case needsFullSync(SyncFullSyncRequirement)
    case noServer

    init(_ state: SyncCoordinator.SyncState) {
        switch state {
        case .idle:
            self = .idle
        case .syncing(let message):
            self = .syncing(message)
        case .syncingMedia(let message):
            // Same wording as the toast — the two used to disagree, the sheet
            // showing a flat "Syncing media…" while the toast counted files.
            self = .syncing(message)
        case .success(let summary):
            self = .success(summary)
        case .error(let message):
            self = .error(message)
        case .needsFullSync(let requirement):
            self = .needsFullSync(requirement)
        case .noServer:
            self = .noServer
        }
    }
}

/// Shows what the coordinator reports and hands the user's choices back to it.
struct SyncSheet: View {
    @Binding var isPresented: Bool

    @Dependency(\.syncCoordinator) private var coordinator

    @State private var hasServer = true
    @State private var showLogin = false
    @State private var showServerSetup = false

    init(isPresented: Binding<Bool>) {
        _isPresented = isPresented
    }

    var body: some View {
        SyncSheetContent(
            state: hasServer ? SyncSheetState(coordinator.state) : .noServer,
            endpoint: KeychainHelper.loadEndpoint(),
            username: KeychainHelper.loadUsername(),
            logEntries: coordinator.logEntries,
            lastSyncedLabel: lastSyncedLabel,
            onDone: { isPresented = false },
            onChangeServer: { showServerSetup = true },
            onLogout: { coordinator.signOut() },
            onStartSync: { Task { await startSync() } },
            onFullSync: { direction in Task { await coordinator.confirmFullSync(direction: direction) } },
            onMerge: { Task { await coordinator.mergeFullSync() } }
        )
        .sheet(isPresented: $showLogin) {
            LoginSheet(isPresented: $showLogin) {
                Task { await startSync() }
            }
        }
        .sheet(isPresented: $showServerSetup) {
            ServerSetupSheet(isPresented: $showServerSetup) {
                Task { await startSync() }
            }
        }
        .onChange(of: coordinator.requiresLogin, initial: true) { _, needsLogin in
            if needsLogin { showLogin = true }
        }
        // The sheet opens because a sync ended with a question or an error;
        // starting another one here would only bring back the same answer.
        .onAppear { _ = isReadyToSync() }
    }

    private var lastSyncedLabel: String {
        guard let last = coordinator.lastSuccessfulSync else { return L("Never synced") }
        return L("Last synced \(last.formatted(.relative(presentation: .numeric)))")
    }
}

private extension SyncSheet {
    /// Asks for the server or the account if one is missing.
    func isReadyToSync() -> Bool {
        hasServer = KeychainHelper.loadEndpoint() != nil
        guard hasServer else { return false }
        guard KeychainHelper.loadHostKey()?.isEmpty == false else {
            showLogin = true
            return false
        }
        return true
    }

    func startSync() async {
        if isReadyToSync() { await coordinator.startSync() }
    }
}
