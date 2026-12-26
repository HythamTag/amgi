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
                        Text("Check My Cards", bundle: .module)
                        Spacer()
                        if model.isChecking { ProgressView() }
                    }
                }
                .disabled(model.isChecking || model.isResetting)
            } header: {
                Text(L("Cards"))
            } footer: {
                Text(L("Looks for damage in the file that holds your cards, and repairs it where it can."))
            }

            Section {
                Button(L("Reset Everything…"), role: .destructive) {
                    resetProfileID = AccountStore.shared.selectedID
                    showResetConfirm = true
                }
                .disabled(model.isChecking || model.isResetting)
            } footer: {
                Text(L("Deletes the cards of this profile and signs it out of syncing. Only what was synced or saved in a backup can come back."))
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
        .navigationTitle(L("Check and Reset"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(
            L("Reset Everything?"),
            isPresented: $showResetConfirm,
            presenting: resetProfileID
        ) { profileID in
            Button(L("Reset"), role: .destructive) { Task { await model.resetEverything(for: profileID) } }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("All cards of this profile are deleted, with their pictures, sounds and your answers. Other profiles stay as they are. This cannot be undone.", bundle: .module)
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
