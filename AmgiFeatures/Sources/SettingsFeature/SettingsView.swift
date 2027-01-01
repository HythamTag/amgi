//
//  SettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

import Handwriting
package import SwiftUI
import Theme
package import AppCore
import AppShared
package import SubjectsFeature
import TemplatesFeature
import UI

/// The settings as one list. A category opens on top of it, so that there is
/// never a second list beside the menu.
package struct SettingsView: View {
    private let onSwitchProfile: (AmgiAccount) async -> Void
    private let onDone: (() -> Void)?
    private let store: FolderStore
    @Binding private var request: SettingsRequest?

    /// - Parameters:
    ///   - onSwitchProfile: profile switching closes/reopens the collection,
    ///     cancels sync and flips the keychain anchor — composition-root work
    ///     that lives in `RootFeature/ProfileSwitching.swift`. Same shape as
    ///     `LibraryView.onSwitchProfile`.
    ///   - onDone: closes the settings where they are a sheet.
    ///   - request: a page that another place of the app asked to open.
    package init(
        store: FolderStore, request: Binding<SettingsRequest?> = .constant(nil),
        onSwitchProfile: @escaping (AmgiAccount) async -> Void, onDone: (() -> Void)? = nil
    ) {
        self.store = store
        _request = request
        self.onSwitchProfile = onSwitchProfile
        self.onDone = onDone
    }

    /// Some pages have pages of their own.
    @State private var path = NavigationPath()
    @State private var problem: ProblemReport?
    @Environment(\.palette) private var palette

    package var body: some View {
        NavigationStack(path: $path) {
            list.navigationDestination(for: SettingsCategory.self) { page($0).sideMenuButton() }
        }
        .onChange(of: request, initial: true) { _, new in
            guard let new else { return }
            path = switch new {
            case .list: NavigationPath()
            case .storage: NavigationPath([SettingsCategory.safety, .storage])
            }
            request = nil
        }
        .sheet(item: $problem) { ProblemSheet($0) {} }
    }

    // MARK: - List

    private var list: some View {
        List {
            Group {
                Section {
                    row(.handwriting)
                    row(.assistant)
                    row(.review)
                }
                Section {
                    row(.appearance)
                }
                Section {
                    row(.safety)
                    row(.help)
                }
            }
            .groupedRows()
        }
        .groupedPage(isLeading: true)
        .navigationTitle(L("Settings"))
        .sideMenuButton()
        .toolbar {
            if let onDone {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done"), action: onDone).accessibilityIdentifier("settings.done")
                }
            }
        }
    }

    private func row(_ category: SettingsCategory, detail: String? = nil) -> some View {
        NavigationLink(value: category) {
            HStack(spacing: AmgiSpacing.md) {
                SettingsIconTile(systemImage: category.symbol, tone: category.tone)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(category.title).foregroundStyle(palette.textPrimary)
                    if let contents = category.contents {
                        Text(contents).amgiFont(.caption).foregroundStyle(palette.textSecondary)
                    }
                }
                Spacer(minLength: AmgiSpacing.sm)
                if let detail {
                    Text(detail)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, category.contents == nil ? 0 : AmgiSpacing.xs)
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("settings.\(category)")
    }

    // MARK: - Page

    @ViewBuilder
    private func page(_ category: SettingsCategory) -> some View {
        switch category {
        case .handwriting: HandwritingSettingsView()
        case .assistant:
            pages(of: category) {
                NavigationLink { AssistantSettingsList() } label: { Text("AI Providers", bundle: .module) }
                    .accessibilityIdentifier("settings.assistant.providers")
                NavigationLink { AskPromptsView() } label: { Text("Prompt Shortcuts", bundle: .module) }
                    .accessibilityIdentifier("settings.assistant.prompts")
            }
        case .review: ReviewSettingsView(store: store)
        case .templates: DeckTemplateListView()
        case .appearance: AppearanceSettingsView(manager: .shared)
        case .safety:
            pages(of: category) {
                row(.sync)
                row(.backups)
                row(.storage)
                row(.profiles, detail: AccountStore.shared.current.displayName)
            }
        case .sync: SyncSettingsView()
        case .backups: BackupsView(store: store)
        case .storage:
            StorageView(store: store) { MediaCheckResultView() } emptyCards: { EmptyCardsView() } repair: { MaintenanceView() }
        case .profiles: AccountsSettingsView(onSwitchProfile: onSwitchProfile)
        case .help:
            pages(of: category) {
                row(.howTo)
                row(.about, detail: appVersion)
                Button(L("Something's Wrong…"), systemImage: "exclamationmark.bubble") { problem = ProblemReport(hasPicture: false) }
                    .accessibilityIdentifier("settings.problem")
            }
        case .howTo: HowThingsWorkView()
        case .about: AboutView()
        }
    }

    private func pages(of category: SettingsCategory, @ViewBuilder _ rows: @escaping () -> some View) -> some View {
        SettingsPage { Section { rows() } }
            .navigationTitle(category.title)
            .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Trailing values

    private var appVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }
}

/// A page of the settings that another place of the app opens.
package enum SettingsRequest: Equatable {
    case list, storage
}

enum SettingsCategory: Hashable {
    /// The first page. Each says in a few words what is in it.
    case handwriting, assistant, review, appearance, safety, help
    /// One page further.
    case templates, sync, backups, storage, profiles, howTo, about

    var title: String {
        switch self {
        case .handwriting: L("Writing")
        case .assistant: L("AI Help")
        case .review: L("Studying")
        case .appearance: L("Look")
        case .safety: L("Sync and Backups")
        case .help: L("Help")
        case .templates: L("Card Designs")
        case .sync: L("Sync")
        case .backups: L("Backups")
        case .storage: L("Files and Space")
        case .profiles: L("Profiles")
        case .howTo: L("How Things Work")
        case .about: L("About Amgi")
        }
    }

    var contents: String? {
        switch self {
        case .handwriting: L("Pencil, finger, and writing that turns into type")
        case .assistant: L("AI providers and prompt shortcuts")
        case .review: L("Reminder, breaks, and how cards look")
        case .appearance: L("Colours, slides, icon and font")
        case .safety: L("Other devices, copies, space, profiles")
        case .help: L("How things work, and about the app")
        default: nil
        }
    }

    var symbol: String {
        switch self {
        case .profiles: "person.crop.circle"
        case .sync: "arrow.triangle.2.circlepath"
        case .review: "rectangle.on.rectangle"
        case .templates: "doc.text"
        case .handwriting: "pencil.tip"
        case .safety: "arrow.triangle.2.circlepath"
        case .help: "questionmark"
        case .assistant: "lightbulb"
        case .backups: "clock.arrow.circlepath"
        case .storage: "internaldrive"
        case .appearance: "paintpalette"
        case .howTo: "play.rectangle"
        case .about: "info"
        }
    }

    var tone: SettingsTone {
        switch self {
        case .profiles, .about, .handwriting: .accent
        case .sync, .storage, .safety: .info
        case .appearance, .backups: .mature
        case .review, .howTo, .assistant: .review
        case .templates, .help: .learning
        }
    }
}

#if DEBUG
#Preview {
    SettingsView(store: FolderStore(), onSwitchProfile: { _ in })
}
#endif
