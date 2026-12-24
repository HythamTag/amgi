//
//  SyncSheetContent.swift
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
import SwiftUINavigation

// MARK: - Content

/// The sync sheet as a function of its state: no dependencies, no loading.
struct SyncSheetContent: View {
    @Environment(\.palette) private var palette

    let state: SyncSheetState
    let endpoint: String?
    let username: String?
    let logEntries: [SyncLogEntry]
    let lastSyncedLabel: String
    let onDone: () -> Void
    let onChangeServer: () -> Void
    let onLogout: () -> Void
    let onStartSync: () -> Void
    let onFullSync: (SyncDirection) -> Void
    let onMerge: () -> Void

    /// Direction awaiting the user's "this cannot be undone" confirmation.
    @State private var pendingChoice: SyncDirection?
    /// The engine reports no progress for a sync, so the elapsed time is all
    /// that tells a slow one from a stuck one.
    @State private var syncStartedAt = Date.now

    private var isSyncing: Bool {
        if case .syncing = state { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    status
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
                if case .needsFullSync = state { fullSyncChoices }
                if let endpoint { account(endpoint) }
                if !logEntries.isEmpty { log }
            }
            .groupedPage()
            .navigationTitle(L("Sync"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { onDone() }
                }
            }
        }
        .onChange(of: isSyncing) { syncStartedAt = .now }
        .alert(
            L("This cannot be undone"), isPresented: Binding($pendingChoice), presenting: pendingChoice
        ) { choice in
            Button(choice == .download ? L("Replace Local") : L("Replace Server"), role: .destructive) {
                onFullSync(choice)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { choice in
            Text(warning(before: choice))
        }
    }

    // MARK: - Status

    @ViewBuilder
    private var status: some View {
        switch state {
        case .idle:
            ContentUnavailableView {
                Label(lastSyncedLabel, systemImage: "arrow.triangle.2.circlepath")
            } actions: {
                Button(L("Sync Now")) { onStartSync() }
                    .buttonStyle(.borderedProminent)
            }
        case .syncing(let message):
            ContentUnavailableView {
                ProgressView()
                    .controlSize(.large)
                Text(message)
            } description: {
                Text(syncStartedAt, style: .timer)
                    .monospacedDigit()
                    .accessibilityLabel(L("Sync running"))
                // Users who think the sync needs this sheet sit and watch it.
                Text("You can close this \u{2014} syncing continues.", bundle: .module)
            }
        case .success(let summary):
            ContentUnavailableView {
                Label(L("Sync Complete"), systemImage: "checkmark.circle")
            } description: {
                VStack(spacing: AmgiSpacing.xs) { counts(summary) }
            }
        case .error(let message):
            ContentUnavailableView {
                Label(L("Sync Failed"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
                    .textSelection(.enabled)
            } actions: {
                Button(L("Retry")) { onStartSync() }
                    .buttonStyle(.borderedProminent)
            }
        case .needsFullSync(let requirement):
            ContentUnavailableView {
                Label(L("Full Sync Required"), systemImage: "arrow.triangle.2.circlepath")
            } description: {
                Text(requirement.reason)
            }
        case .noServer:
            ContentUnavailableView {
                Label(L("No Server Configured"), systemImage: "server.rack")
            } description: {
                Text(
                    KeychainHelper.migrationNotice
                        ?? L("Set up a sync server to keep your collection in sync across devices.")
                )
            } actions: {
                Button(L("Set Up Server")) { onChangeServer() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    @ViewBuilder
    private func counts(_ summary: SyncSummary) -> some View {
        if summary.cardsPulled > 0 { Text("\u{2193} \(summary.cardsPulled) cards received", bundle: .module) }
        if summary.cardsPushed > 0 { Text("\u{2191} \(summary.cardsPushed) cards sent", bundle: .module) }
        if summary.notesPulled > 0 { Text("\u{2193} \(summary.notesPulled) notes received", bundle: .module) }
        if summary.notesPushed > 0 { Text("\u{2191} \(summary.notesPushed) notes sent", bundle: .module) }
        if summary == SyncSummary() { Text("Everything up to date", bundle: .module) }
    }

    // MARK: - Full sync

    private var fullSyncChoices: some View {
        Section {
            choice(
                L("Merge (combine both)"), L("Keeps cards from both sides; conflicts use newest"),
                systemImage: "arrow.triangle.merge"
            ) { onMerge() }
            choice(
                L("Replace local with server"), L("Local-only changes will be lost"),
                systemImage: "arrow.down.circle", role: .destructive
            ) { pendingChoice = .download }
            choice(
                L("Replace server with local"), L("Server-only changes will be lost"),
                systemImage: "arrow.up.circle", role: .destructive
            ) { pendingChoice = .upload }
        }
        .groupedRows()
    }

    private func choice(
        _ title: String, _ consequence: String, systemImage: String,
        role: ButtonRole? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            Label {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(title)
                    Text(consequence)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }

    private func warning(before choice: SyncDirection) -> String {
        switch choice {
        case .download:
            return L("Your local collection will be permanently overwritten with the server's copy. Any cards or reviews that exist only locally will be lost.")
        case .upload:
            return L("The server's collection will be permanently overwritten with your local copy. Any cards or reviews that exist only on the server will be lost.")
        }
    }

    // MARK: - Account and log

    private func account(_ endpoint: String) -> some View {
        Section {
            LabeledContent(L("Server"), value: endpoint)
            if let username, !username.isEmpty {
                LabeledContent(L("Username"), value: username)
            }
            Button(L("Change Server")) { onChangeServer() }
                .disabled(isSyncing)
            if username != nil {
                Button(L("Log Out"), role: .destructive) { onLogout() }
            }
        } footer: {
            Text(lastSyncedLabel)
        }
        .groupedRows()
    }

    private var log: some View {
        Section {
            DisclosureGroup(L("Details")) {
                ForEach(logEntries) { entry in
                    LabeledContent {
                        Text(entry.timestamp, format: .dateTime.hour().minute().second())
                            .monospacedDigit()
                    } label: {
                        Text(entry.message)
                            .foregroundStyle(color(for: entry.level))
                    }
                    .amgiFont(.caption)
                }
            }
        }
        .groupedRows()
    }

    private func color(for level: SyncLogEntry.Level) -> Color {
        switch level {
        case .info: palette.textPrimary
        case .warning: palette.warning
        case .error: palette.danger
        }
    }
}
