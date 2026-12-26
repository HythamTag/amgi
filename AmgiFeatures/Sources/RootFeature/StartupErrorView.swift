//
//  StartupErrorView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

import AppCore
import AppShared
import Theme
import UI
import AnkiSync
import Foundation
import SwiftUI

/// Shown when the collection could not be opened at launch.
///
/// Exists so a damaged collection is recoverable in-app. Opening used to be
/// a `try!`, which turned a corrupt `collection.anki2` — the state an
/// interrupted full-download or import leaves behind — into a permanent
/// crash loop whose only remedy was delete-and-reinstall, destroying
/// whatever had not been synced.
struct StartupErrorView: View {
    let message: String

    @Environment(\.palette) private var palette
    @State private var showResetConfirm = false
    @State private var didReset = false
    @State private var isResetting = false
    @State private var resetError: String?

    var body: some View {
        VStack(spacing: AmgiSpacing.lg) {
            Image(systemName: "exclamationmark.triangle")
                .amgiFont(.displayHero)
                .foregroundStyle(palette.textSecondary)

            Text("Couldn't open your cards", bundle: .module)
                .amgiFont(.cardTitle)

            Text(message)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center)

            if didReset {
                Text("The cards were deleted. Close and open Amgi, then sync to get back what was synced.", bundle: .module)
                    .amgiStatusText(.info, font: .caption)
                    .multilineTextAlignment(.center)
            } else {
                Text("If you sync, your cards are safe on the server and will come back after a reset.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)

                if let resetError {
                    Text(resetError)
                        .amgiStatusText(.danger, font: .caption)
                        .multilineTextAlignment(.center)
                }

                Button(L("Delete This Profile's Cards…"), role: .destructive) {
                    showResetConfirm = true
                }
                .buttonStyle(.amgiProminent)
                .disabled(isResetting)
            }
        }
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .themedRoot()
        .alert(
            L("Delete this profile's cards?"),
            isPresented: $showResetConfirm
        ) {
            Button(L("Delete Cards"), role: .destructive) { reset() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text("All cards of this profile on this device are deleted, and it is signed out of syncing. Other profiles stay as they are. This cannot be undone.", bundle: .module)
        }
    }

    private func reset() {
        guard !isResetting else { return }
        isResetting = true
        resetError = nil
        let profileID = AccountStore.shared.selectedID
        Task {
            defer { isResetting = false }
            do {
                try await CollectionTransition.live.recoverAtStartup(
                    profileID: profileID, clearCredentials: KeychainHelper.removeAll(forProfile:)
                )
                didReset = true
            } catch {
                resetError = error.localizedDescription
            }
        }
    }
}
