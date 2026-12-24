//
//  SettingsView.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 28.04.2026.
//

package import SwiftUI
import Theme
package import AppCore
import AppShared
import BrowseFeature
import TemplatesFeature
import UI

/// Settings the way the system app shows them: the categories in a list, the
/// selected one beside it. On iPhone a category opens on top of the list.
package struct SettingsView: View {
    private let onSwitchProfile: (AmgiAccount) async -> Void

    /// - Parameter onSwitchProfile: profile switching closes/reopens the
    ///   collection, cancels sync and flips the keychain anchor — composition-
    ///   root work that lives in `RootFeature/ProfileSwitching.swift`. Same
    ///   shape as `LibraryView.onSwitchProfile`.
    package init(onSwitchProfile: @escaping (AmgiAccount) async -> Void) {
        self.onSwitchProfile = onSwitchProfile
    }

    @State private var selection: SettingsCategory?
    @Environment(\.palette) private var palette
    @Environment(\.dictionarySettings) private var dictionarySettings
    @Environment(\.horizontalSizeClass) private var sizeClass

    package var body: some View {
        NavigationSplitView {
            list
        } detail: {
            NavigationStack { page }
                .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            if sizeClass == .regular, selection == nil { selection = .appearance }
        }
    }

    // MARK: - List

    private var list: some View {
        List(selection: $selection) {
            Group {
                Section {
                    row(.profiles, detail: AccountStore.shared.current.displayName)
                    row(.sync)
                }
                Section {
                    row(.appearance, detail: themeName)
                    row(.review)
                    row(.wordSpotlight)
                        .accessibilityIdentifier("settings.wordSpotlight")
                }
                Section {
                    row(.reader)
                    if dictionarySettings != nil { row(.dictionaries) }
                }
                Section {
                    row(.templates)
                    row(.codeEditor)
                    row(.tags)
                }
                Section {
                    row(.backups)
                    row(.database)
                    row(.emptyCards)
                    row(.media)
                }
                Section {
                    row(.about, detail: appVersion)
                }
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(L("Settings"))
        .navigationSplitViewColumnWidth(min: 300, ideal: 340, max: 420)
    }

    private func row(_ category: SettingsCategory, detail: String? = nil) -> some View {
        NavigationLink(value: category) {
            HStack(spacing: AmgiSpacing.md) {
                SettingsIconTile(systemImage: category.symbol, tone: category.tone)
                Text(category.title)
                Spacer(minLength: AmgiSpacing.sm)
                if let detail {
                    Text(detail)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Page

    @ViewBuilder
    private var page: some View {
        switch selection ?? .appearance {
        case .profiles: AccountsSettingsView(onSwitchProfile: onSwitchProfile)
        case .sync: SyncSettingsView()
        case .appearance: AppearanceSettingsView(manager: .shared)
        case .review: ReviewSettingsView()
        case .wordSpotlight: WordSpotlightSettingsView()
        case .reader: ReaderSettingsView()
        case .dictionaries: if let dictionarySettings { dictionarySettings.settings() }
        case .templates: DeckTemplateListView()
        case .codeEditor: CodeEditorSettingsView()
        case .tags: TagsView()
        case .backups: BackupView(username: AccountStore.shared.current.displayName)
        case .database: MaintenanceView()
        case .emptyCards: EmptyCardsView()
        case .media: MediaCheckResultView()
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

private enum SettingsCategory: Hashable {
    case profiles, sync
    case appearance, review, wordSpotlight
    case reader, dictionaries
    case templates, codeEditor, tags
    case backups, database, emptyCards, media
    case about

    var title: String {
        switch self {
        case .profiles: L("Profiles")
        case .sync: L("Sync Server")
        case .appearance: L("Appearance")
        case .review: L("Review")
        case .wordSpotlight: L("Word Spotlight")
        case .reader: L("Reader Display")
        case .dictionaries: L("Dictionaries")
        case .templates: L("Manage Templates")
        case .codeEditor: L("Code Editor")
        case .tags: L("Manage Tags")
        case .backups: L("Backups")
        case .database: L("Maintenance")
        case .emptyCards: L("Empty Cards")
        case .media: L("Media Check")
        case .about: L("About Amgi")
        }
    }

    var symbol: String {
        switch self {
        case .profiles: "person.crop.circle"
        case .sync: "arrow.triangle.2.circlepath"
        case .appearance: "paintpalette"
        case .review: "timer"
        case .wordSpotlight: "text.magnifyingglass"
        case .reader: "book"
        case .dictionaries: "character.book.closed"
        case .templates: "doc.text"
        case .codeEditor: "chevron.left.forwardslash.chevron.right"
        case .tags: "tag"
        case .backups: "clock.arrow.circlepath"
        case .database: "internaldrive"
        case .emptyCards: "square.dashed"
        case .media: "photo"
        case .about: "info"
        }
    }

    var tone: SettingsTone {
        switch self {
        case .profiles, .wordSpotlight, .about: .accent
        case .sync, .database: .info
        case .appearance, .backups: .mature
        case .review: .review
        case .reader, .templates, .media: .learning
        case .dictionaries, .emptyCards: .danger
        case .codeEditor: .link
        case .tags: .neutral
        }
    }
}

#if DEBUG
#Preview {
    SettingsView(onSwitchProfile: { _ in })
}
#endif
