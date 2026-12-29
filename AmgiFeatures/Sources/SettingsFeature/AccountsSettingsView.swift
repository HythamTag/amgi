//
//  AccountsSettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 05.05.2026.
//

import AppShared
import SwiftUI
import Theme
import UI
import AppCore
import AnkiSync
import CasePaths
import SwiftUINavigation

/// Profile picker / manager. Each row is one `AmgiAccount`; the active
/// row shows a checkmark, tapping any other switches immediately. Add
/// via `+`, swipe to delete (with optional "delete files" prompt).
struct AccountsSettingsView: View {
    /// Composition-root work: closes/reopens the collection, cancels sync and
    /// flips the keychain anchor, so it stays in `AmgiAppApp.swift` and
    /// arrives here through `SettingsView`.
    let onSwitchProfile: (AmgiAccount) async -> Void

    @State private var store = AccountStore.shared
    @State private var destination: Destination?

    /// One axis for the add sheet and both delete alerts. The add sheet's
    /// name field and validation error only exist while it's up, so they
    /// ride along in the case rather than as two more `@State`s that outlive
    /// it — and a delete error can no longer be raised over a live sheet.
    @CasePathable
    enum Destination {
        case add(NewProfile)
        case confirmDelete(AmgiAccount)
        case deleteFailed(String)
    }

    /// In-flight new profile: the name the sheet's text field edits, plus
    /// whatever `AccountStore.add` rejected it with.
    struct NewProfile {
        var name = ""
        var error: String?
    }

    @Environment(\.palette) private var palette

    var body: some View {
        List {
            profilesSection
            addSection
        }
        .groupedPage()
        .navigationTitle(L("Profiles"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: Binding($destination.add)) {
            addProfileSheet
        }
        .alert(
            L("Delete \(pendingDelete?.displayName ?? "")?"),
            isPresented: Binding($destination.confirmDelete),
            presenting: pendingDelete
        ) { account in
            Button(L("Delete Only the Profile"), role: .destructive) {
                attemptDelete(account, deleteFiles: false)
            }
            Button(L("Delete the Profile and Its Files"), role: .destructive) {
                attemptDelete(account, deleteFiles: true)
            }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("The files are its cards, pictures, sounds and your answers. If you delete only the profile, they stay on this device and come back when you add the profile again.", bundle: .module)
        }
        .alert(
            L("The profile was not deleted"),
            isPresented: Binding($destination.deleteFailed)
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }

    private var pendingDelete: AmgiAccount? {
        if case .confirmDelete(let account) = destination { return account }
        return nil
    }

    private var deleteError: String? {
        if case .deleteFailed(let message) = destination { return message }
        return nil
    }

    private var pendingAdd: NewProfile? {
        if case .add(let draft) = destination { return draft }
        return nil
    }

    private var addError: String? { pendingAdd?.error }

    /// The add sheet's text field edits the draft in place inside
    /// `destination`, so there's no second copy of the name to keep in sync.
    private var newName: Binding<String> {
        Binding(
            get: { pendingAdd?.name ?? "" },
            set: { newValue in
                guard var draft = pendingAdd else { return }
                draft.name = newValue
                destination = .add(draft)
            }
        )
    }

    private var profilesSection: some View {
        Section {
            ForEach(store.accounts) { account in
                profileRow(account)
                    .listRowBackground(palette.surfaceElevated)
            }
        } header: {
            Text(L("Profiles"))
        }
    }

    private var addSection: some View {
        Section {
            Button {
                destination = .add(NewProfile())
            } label: {
                HStack(spacing: AmgiSpacing.md) {
                    SettingsIconTile(systemImage: "plus", tone: .accent)
                    Text("New Profile", bundle: .module)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                }
            }
            .listRowBackground(palette.surfaceElevated)
        } footer: {
            Text("Each profile has its own cards and answers. Tap one to change to it.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private var addProfileSheet: some View {
        NavigationStack {
            SettingsPage {
                Section {
                    TextField(
                        L("Name"),
                        text: newName,
                        prompt: Text("e.g. Korean", bundle: .module).foregroundStyle(palette.textTertiary)
                    )
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .labelsHidden()
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .onSubmit(attemptAdd)
                } header: {
                    Text(L("Name"))
                } footer: {
                    if let addError { Text(addError).foregroundStyle(palette.danger) }
                }
            }
            .navigationTitle(L("New Profile"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { destination = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Add")) { attemptAdd() }
                        .disabled(newName.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

}

private extension AccountsSettingsView {
    func profileRow(_ account: AmgiAccount) -> some View {
        HStack(spacing: 0) {
            profileButton(account)
                .buttonStyle(.plain)
            if canDelete(account) { MoreMenu(for: account.displayName) { deleteButton(account) } }
        }
        .swipeActions(edge: .trailing) { if canDelete(account) { deleteButton(account) } }
    }

    private func profileButton(_ account: AmgiAccount) -> some View {
        Button {
            guard account.id != store.selectedID else { return }
            Task { await onSwitchProfile(account) }
        } label: {
            HStack(spacing: AmgiSpacing.md) {
                ProfileMonogram(name: account.displayName)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(account.displayName)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                    Text("Created \(account.createdAt.formatted(date: .abbreviated, time: .omitted))", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: AmgiSpacing.sm)
                if account.id == store.selectedID {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
            }
        }
    }

    /// Not the one that is open now.
    func canDelete(_ account: AmgiAccount) -> Bool { account.id != store.selectedID && store.accounts.count > 1 }

    func deleteButton(_ account: AmgiAccount) -> some View {
        Button(L("Delete"), systemImage: "trash", role: .destructive) { destination = .confirmDelete(account) }
    }

    func attemptAdd() {
        guard var draft = pendingAdd else { return }
        do {
            _ = try store.add(displayName: draft.name)
            destination = nil
        } catch {
            draft.error = error.localizedDescription
            destination = .add(draft)
        }
    }

    func attemptDelete(_ account: AmgiAccount, deleteFiles: Bool) {
        do {
            try store.remove(account, deleteFiles: deleteFiles)
            KeychainHelper.deleteAll(forProfile: account.id)
            destination = nil
        } catch {
            destination = .deleteFailed(error.localizedDescription)
        }
    }
}

// MARK: - Monogram

/// The design's gradient profile avatar, at row scale. Uses the same
/// accent→link ramp as the mock's `linear-gradient(135deg,#0a84ff,#5e5ce6)`,
/// resolved from the palette so it follows the active theme.
private struct ProfileMonogram: View {
    @Environment(\.palette) private var palette

    let name: String

    private var initial: String {
        String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
    }

    var body: some View {
        Text(initial)
            .amgiFont(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(
                LinearGradient(
                    colors: [palette.accent, palette.link],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Circle()
            )
    }
}

#if DEBUG

// MARK: - Preview

#Preview {
    NavigationStack { AccountsSettingsView(onSwitchProfile: { _ in }) }
}
#endif
