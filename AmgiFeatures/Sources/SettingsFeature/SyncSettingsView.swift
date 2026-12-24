//
//  SyncSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import SwiftUI
import Theme
import AppCore
import AnkiSync
import Dependencies
import Sharing
import SyncFeature

struct SyncSettingsView: View {
    @Shared(.syncMode) private var syncMode
    @Shared(.appStorage(SyncPreferences.Keys.automatic)) private var syncsAutomatically = true
    @State private var endpoint: String?
    @State private var username: String?
    @State private var isLoggedIn = false
    @State private var showServerSetup = false
    @State private var showLogin = false
    @State private var showDisableConfirm = false
    @State private var showLogoutConfirm = false

    @Dependency(\.syncCoordinator) private var syncCoordinator

    var body: some View {
        SettingsPage {
            if let endpoint {
                configuredSections(endpoint: endpoint)
            } else {
                disabledSection
            }
        }
        .navigationTitle(L("Sync"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showServerSetup) {
            ServerSetupView(onSave: refreshAccount)
        }
        .syncLoginSheet(isPresented: $showLogin, onSuccess: refreshAccount)
        .onAppear(perform: refreshAccount)
        .confirmationDialog(
            L("Disable Sync?"),
            isPresented: $showDisableConfirm,
            titleVisibility: .visible
        ) {
            Button(L("Disable"), role: .destructive) { disableSync() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("Removes the server, credentials, and switches the app to local-only mode.", bundle: .module)
        }
    }

    // MARK: - Configured

    @ViewBuilder
    private func configuredSections(endpoint: String) -> some View {
        Section {
            LabeledContent("URL", value: endpoint)
        } header: {
            Text(L("Server"))
        }

        Section {
            if isLoggedIn {
                if let username, !username.isEmpty {
                    LabeledContent(L("Username"), value: username)
                }
            } else {
                Button(L("Sign In")) {
                    showLogin = true
                }
            }
        } header: {
            Text(L("Account"))
        }

        Section {
            Toggle(L("Sync Automatically"), isOn: Binding($syncsAutomatically))
            if let last = syncCoordinator.lastSuccessfulSync {
                LabeledContent(L("Last Synced"), value: last.formatted(.relative(presentation: .named)))
            }
        } footer: {
            Text(L("Syncs when you open the app and after you study. If both sides changed too much to combine, the app asks you what to keep."))
        }

        Section {
            Button(L("Change Server…")) {
                showServerSetup = true
            }
            if isLoggedIn {
                Button(L("Log Out…"), role: .destructive) {
                    showLogoutConfirm = true
                }
                .confirmationDialog(
                    L("Log out?"),
                    isPresented: $showLogoutConfirm,
                    titleVisibility: .visible
                ) {
                    Button(L("Log Out"), role: .destructive) { logout() }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text("Removes the stored credentials for this server. Your local collection is unaffected; you can sign in again at any time.", bundle: .module)
                }
            }
        }

        Section {
            Button(L("Disable Sync (Local Only)…"), role: .destructive) {
                showDisableConfirm = true
            }
        } footer: {
            Text(L("Stops syncing. Your local collection is unaffected."))
        }
    }

    // MARK: - Not configured

    @ViewBuilder
    private var disabledSection: some View {
        Section {
            LabeledContent(L("Sync"), value: L("Disabled"))
            Button(L("Set Up Server…")) {
                showServerSetup = true
            }
        } footer: {
            Text(KeychainHelper.migrationNotice ?? L("Amgi works offline. To sync across devices, add a compatible server you’re authorized to use."))
        }
    }
}

private extension SyncSettingsView {
    func refreshAccount() {
        endpoint = KeychainHelper.loadEndpoint()
        username = KeychainHelper.loadUsername()
        isLoggedIn = KeychainHelper.loadHostKey()?.isEmpty == false
    }

    func logout() {
        syncCoordinator.signOut()
        refreshAccount()
    }

    func disableSync() {
        KeychainHelper.deleteEndpoint()
        logout()
        $syncMode.withLock { $0 = .local }
    }
}

private struct ServerSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Shared(.syncMode) private var syncMode
    @State private var url: String = KeychainHelper.loadEndpoint() ?? ""
    @State private var endpointError: String?
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            SettingsPage {
                Section {
                    TextField(
                        L("Sync server URL"),
                        text: $url,
                        // Explicit prompt: the default placeholder picks up
                        // the tint and renders accent-blue inside the group.
                        prompt: Text("https://sync.example.com", bundle: .module)
                            .foregroundStyle(palette.textTertiary)
                    )
                        .labelsHidden()
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    .onSubmit(save)
                } header: {
                    Text(L("Sync Server URL"))
                } footer: {
                    Text(endpointError ?? L("Enter the URL of your Anki-compatible sync server."))
                }
            }
            .navigationTitle(L("Sync Server"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Save"), action: save)
                        .disabled(trimmed.isEmpty)
                }
            }
        }
    }

    private var trimmed: String {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension ServerSetupView {
    func save() {
        do {
            let normalized = try SyncEndpoint.normalized(trimmed)
            try KeychainHelper.saveEndpoint(normalized)
            endpointError = nil
            $syncMode.withLock { $0 = .custom }
            onSave()
            dismiss()
        } catch {
            endpointError = error.localizedDescription
        }
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { SyncSettingsView() }
}
#endif
