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

/// Settings the way the system app shows them: the categories in a list, the
/// selected one beside it. On iPhone a category opens on top of the list.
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

    @State private var selection: SettingsCategory?
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    package var body: some View {
        NavigationSplitView(columnVisibility: .constant(.all)) {
            list
        } detail: {
            NavigationStack { page }
                .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            if sizeClass == .regular, selection == nil { selection = .review }
        }
        .onChange(of: request, initial: true) { _, new in
            guard let new else { return }
            switch new {
            case .storage: selection = .storage
            }
            request = nil
        }
    }

    // MARK: - List

    private var list: some View {
        List(selection: $selection) {
            Section {
                row(.profiles, detail: AccountStore.shared.current.displayName)
                row(.sync)
            }
            Section(L("Learning")) {
                row(.review)
                row(.reminder)
                row(.templates)
                row(.language)
            }
            Section(L("Slides and Writing")) {
                row(.paper)
                row(.handwriting)
                row(.assistant)
            }
            Section(L("Keep It Safe and Tidy")) {
                row(.backups)
                row(.storage)
            }
            Section(L("App")) {
                row(.appearance, detail: themeName)
                row(.howTo)
                row(.about, detail: appVersion)
            }
        }
        .groupedPage()
        .navigationTitle(L("Settings"))
        .toolbar(removing: .sidebarToggle)
        .sideMenuButton()
        .toolbar {
            if let onDone {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done"), action: onDone).accessibilityIdentifier("settings.done")
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 420)
    }

    private func row(_ category: SettingsCategory, detail: String? = nil) -> some View {
        NavigationLink(value: category) {
            HStack(spacing: AmgiSpacing.md) {
                SettingsIconTile(systemImage: category.symbol, tone: category.tone)
                // The system would write the chosen one white on white.
                Text(category.title).foregroundStyle(palette.textPrimary)
                Spacer(minLength: AmgiSpacing.sm)
                if let detail {
                    Text(detail)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(selection == category && sizeClass != .compact ? palette.accentSoft : palette.surfaceElevated)
        .accessibilityIdentifier("settings.\(category)")
    }

    // MARK: - Page

    @ViewBuilder
    private var page: some View {
        switch selection ?? .review {
        case .profiles: AccountsSettingsView(onSwitchProfile: onSwitchProfile)
        case .sync: SyncSettingsView()
        case .review: ReviewSettingsView()
        case .reminder: ReminderSettingsView(store: store)
        case .templates: DeckTemplateListView()
        case .language: LanguageSettingsView()
        case .paper: PaperSettingsView()
        case .handwriting: HandwritingSettingsView()
        case .assistant: AssistantSettingsList()
        case .backups: BackupView(username: AccountStore.shared.current.displayName)
        case .storage:
            StorageView(store: store) { MediaCheckResultView() } emptyCards: { EmptyCardsView() } repair: { MaintenanceView() }
        case .appearance: AppearanceSettingsView(manager: .shared)
        case .howTo: HowThingsWorkView()
        case .about: AboutView()
        }
    }

    // MARK: - Trailing values

    private var themeName: String? {
        let id = ThemeManager.shared.themeID.rawValue
        return ThemeRegistry.shared.allThemes().first { $0.id == id }?.displayName
    }

    private var appVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }
}

/// A page of the settings that another place of the app opens.
package enum SettingsRequest: Equatable {
    case storage
}

private enum SettingsCategory: Hashable {
    case profiles, sync
    case review, reminder, templates, language
    case paper, handwriting, assistant
    case backups, storage
    case appearance, howTo, about

    var title: String {
        switch self {
        case .profiles: L("Profiles")
        case .sync: L("Sync")
        case .review: L("While I Study")
        case .reminder: L("Reminder")
        case .templates: L("Card Templates")
        case .language: L("Language Learning")
        case .paper: L("Pencil and Slides")
        case .handwriting: L("Turn Into Type")
        case .assistant: L("Explain and Solve")
        case .backups: L("Backups")
        case .storage: L("Files and Space")
        case .appearance: L("Appearance")
        case .howTo: L("How Things Work")
        case .about: L("About Amgi")
        }
    }

    var symbol: String {
        switch self {
        case .profiles: "person.crop.circle"
        case .sync: "arrow.triangle.2.circlepath"
        case .review: "rectangle.on.rectangle"
        case .reminder: "bell"
        case .templates: "doc.text"
        case .language: "character.book.closed"
        case .paper: "pencil.tip"
        case .handwriting: "function"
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
        case .profiles, .about: .accent
        case .sync, .handwriting, .storage: .info
        case .appearance, .backups: .mature
        case .review, .paper, .howTo, .assistant: .review
        case .templates, .reminder: .learning
        case .language: .danger
        }
    }
}

#if DEBUG
#Preview {
    SettingsView(store: FolderStore(), onSwitchProfile: { _ in })
}
#endif
