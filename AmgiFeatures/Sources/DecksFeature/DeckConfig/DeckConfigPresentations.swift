//
//  DeckConfigPresentations.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import CasePaths
import SwiftUI
import Theme
import SwiftNavigation
import SwiftUINavigation

struct DeckConfigPresentations: ViewModifier {
    @Binding var destination: DeckConfigDestination?
    let currentAlert: DeckConfigAlert?
    let alertTitle: String
    @Binding var newPresetName: String
    @Binding var renamePresetDraft: String
    let currentPresetName: String?
    let deletingPresetName: String?
    let fallbackPresetName: String?
    let onCreate: () async -> String?
    let onRename: () async -> String?
    let onDelete: () -> Void
    let onDiscard: () -> Void

    func body(content: Content) -> some View {
        content
            .alert(
                alertTitle,
                isPresented: Binding($destination.alert),
                presenting: currentAlert
            ) { alert in
                DeckConfigAlertActions(alert: alert, onDelete: onDelete, onDiscard: onDiscard)
            } message: { alert in
                DeckConfigAlertMessage(
                    alert: alert,
                    deletingPresetName: deletingPresetName,
                    fallbackPresetName: fallbackPresetName
                )
            }
            .alert(
                promptTitle,
                isPresented: Binding($destination.prompt),
                presenting: destination?[case: \.prompt]
            ) { prompt in
                TextField(L("Name"), text: prompt == .createPreset ? $newPresetName : $renamePresetDraft)
                Button(L("Cancel"), role: .cancel) {}
                Button(prompt == .createPreset ? L("Create") : L("Rename")) { confirm(prompt) }
            } message: { prompt in
                if prompt == .createPreset {
                    Text("A copy of \(currentPresetName.map { "\"\($0)\"" } ?? L("this set")). This deck uses it from now on.", bundle: .module)
                }
            }
            .navigationDestination(item: $destination.route) { route in
                switch route {
                case .simulator(let context):
                    FsrsSimulatorView(context: context)
                }
            }
    }

    private var promptTitle: String {
        destination?[case: \.prompt] == .renamePreset ? L("Rename This Set") : L("New Set")
    }

    private func confirm(_ prompt: DeckConfigPrompt) {
        Task {
            let failure = await (prompt == .createPreset ? onCreate() : onRename())
            if let failure { destination = .alert(.presetError(failure)) }
        }
    }
}

struct DeckConfigAlertActions: View {
    let alert: DeckConfigAlert
    let onDelete: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        switch alert {
        case .saveFailed, .fsrsError, .presetError:
            Button(L("OK"), role: .cancel) {}
        case .deletePresetConfirm:
            Button(L("Delete"), role: .destructive) { onDelete() }
            Button(L("Cancel"), role: .cancel) {}
        case .discardChanges:
            Button(L("Leave Without Saving"), role: .destructive) { onDiscard() }
            Button(L("Cancel"), role: .cancel) {}
        }
    }
}

struct DeckConfigAlertMessage: View {
    let alert: DeckConfigAlert
    let deletingPresetName: String?
    let fallbackPresetName: String?

    var body: some View {
        switch alert {
        case .saveFailed(let msg), .presetError(let msg), .fsrsError(_, let msg):
            Text(msg)
        case .deletePresetConfirm:
            if let name = deletingPresetName, let fallback = fallbackPresetName {
                Text("\"\(name)\" will be gone. The decks that use it change to \"\(fallback)\".", bundle: .module)
            } else {
                Text("This set will be gone.", bundle: .module)
            }
        case .discardChanges:
            Text("What you changed here will be lost.", bundle: .module)
        }
    }
}
