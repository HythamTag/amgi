//
//  MaintenanceView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import AppCore
import SwiftUI
import Theme

struct MaintenanceView: View {
    @State private var model = MaintenanceModel()
    @State private var showResetConfirm = false
    @State private var resetProfileID: String?

    @Environment(\.palette) private var palette

    var body: some View {
        SettingsPage {
            Section {
                Button { Task { await model.checkDatabase() } } label: {
                    HStack {
                        Text("Check Database", bundle: .module)
                        Spacer()
                        if model.isChecking { ProgressView() }
                    }
                }
                .disabled(model.isChecking || model.isResetting)
            } header: {
                Text(L("Collection"))
            } footer: {
                Text(L("Verifies the integrity of your local Anki collection."))
            }

            Section {
                NavigationLink(L("Empty Cards")) { EmptyCardsView() }
                NavigationLink(L("Media Check")) { MediaCheckResultView() }
            } header: {
                Text(L("Clean Up"))
            } footer: {
                Text(L("Finds cards without content, and missing or unused images and sounds."))
            }

            Section {
                Button(L("Reset Everything…"), role: .destructive) {
                    resetProfileID = AccountStore.shared.selectedID
                    showResetConfirm = true
                }
                .disabled(model.isChecking || model.isResetting)
            } footer: {
                Text(L("Deletes this profile's collection and credentials. You will need to sync or re-import after."))
            }

            if !model.statusMessage.isEmpty {
                Section {
                    Text(model.statusMessage)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                } header: {
                    Text(L("Status"))
                }
            }
        }
        .navigationTitle(L("Maintenance"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            L("Reset Everything?"),
            isPresented: $showResetConfirm,
            titleVisibility: .visible,
            presenting: resetProfileID
        ) { profileID in
            Button(L("Reset"), role: .destructive) { Task { await model.resetEverything(for: profileID) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("This deletes the active profile's collection database, media, and stored credentials. Other profiles are unaffected. The action cannot be undone.", bundle: .module)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    NavigationStack {
        MaintenanceView()
    }
}
#endif
