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
        .alert(
            L("Stop syncing?"),
            isPresented: $showDisableConfirm
        ) {
            Button(L("Stop Syncing"), role: .destructive) { disableSync() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("The app forgets the server and signs you out. Your cards stay on this device.", bundle: .module)
        }
    }

    // MARK: - Configured

    @ViewBuilder
    private func configuredSections(endpoint: String) -> some View {
        Section {
            LabeledContent(L("Address"), value: endpoint)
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
                    Text("Your cards stay on this device. You can sign in again at any time.", bundle: .module)
                }
            }
        }

        Section {
            Button(L("Stop Syncing…"), role: .destructive) {
                showDisableConfirm = true
            }
        } footer: {
            Text(L("Your cards stay on this device."))
        }
    }

    // MARK: - Not configured

    @ViewBuilder
    private var disabledSection: some View {
        Section {
            LabeledContent(L("Sync"), value: L("Off"))
            Button(L("Set Up Server…")) {
                showServerSetup = true
            }
        } footer: {
            Text(KeychainHelper.migrationNotice ?? L("Amgi works without the internet. To have the same cards on all your devices, add a sync server of your own."))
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
                        L("Address of the Server"),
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
                    Text(L("Address of the Server"))
                } footer: {
                    Text(endpointError ?? L("The address of your own Anki sync server."))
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
