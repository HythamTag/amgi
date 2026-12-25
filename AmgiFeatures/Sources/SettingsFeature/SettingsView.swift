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
import TemplatesFeature
import UI

/// Settings the way the system app shows them: the categories in a list, the
/// selected one beside it. On iPhone a category opens on top of the list.
package struct SettingsView: View {
    private let onSwitchProfile: (AmgiAccount) async -> Void
    private let onDone: (() -> Void)?

    /// - Parameters:
    ///   - onSwitchProfile: profile switching closes/reopens the collection,
    ///     cancels sync and flips the keychain anchor — composition-root work
    ///     that lives in `RootFeature/ProfileSwitching.swift`. Same shape as
    ///     `LibraryView.onSwitchProfile`.
    ///   - onDone: closes the settings where they are a sheet.
    package init(onSwitchProfile: @escaping (AmgiAccount) async -> Void, onDone: (() -> Void)? = nil) {
        self.onSwitchProfile = onSwitchProfile
        self.onDone = onDone
    }

    @State private var selection: SettingsCategory?
    @Environment(\.palette) private var palette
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
                    row(.handwriting)
                        .accessibilityIdentifier("settings.handwriting")
                    row(.templates)
                    row(.language)
                        .accessibilityIdentifier("settings.language")
                }
                Section {
                    row(.backups)
                    row(.maintenance)
                }
                Section {
                    row(.about, detail: appVersion)
                }
            }
            .groupedRows()
        }
        .groupedPage()
        .navigationTitle(L("Settings"))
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
        case .handwriting: HandwritingSettingsView()
        case .templates: DeckTemplateListView()
        case .language: LanguageSettingsView()
        case .backups: BackupView(username: AccountStore.shared.current.displayName)
        case .maintenance: MaintenanceView()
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
    case appearance, review, handwriting, templates, language
    case backups, maintenance
    case about

    var title: String {
        switch self {
        case .profiles: L("Profiles")
        case .sync: L("Sync")
        case .appearance: L("Appearance")
        case .review: L("Review")
        case .handwriting: L("Turn Into Type")
        case .templates: L("Card Templates")
        case .language: L("Language Learning")
        case .backups: L("Backups")
        case .maintenance: L("Maintenance")
        case .about: L("About Amgi")
        }
    }

    var symbol: String {
        switch self {
        case .profiles: "person.crop.circle"
        case .sync: "arrow.triangle.2.circlepath"
        case .appearance: "paintpalette"
        case .review: "rectangle.on.rectangle"
        case .handwriting: "pencil.and.scribble"
        case .templates: "doc.text"
        case .language: "character.book.closed"
        case .backups: "clock.arrow.circlepath"
        case .maintenance: "wrench.and.screwdriver"
        case .about: "info"
        }
    }

    var tone: SettingsTone {
        switch self {
        case .profiles, .about: .accent
        case .sync, .maintenance, .handwriting: .info
        case .appearance, .backups: .mature
        case .review: .review
        case .templates: .learning
        case .language: .danger
        }
    }
}

#if DEBUG
#Preview {
    SettingsView(onSwitchProfile: { _ in })
}
#endif
