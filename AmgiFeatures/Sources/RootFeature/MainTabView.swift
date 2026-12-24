//
//  MainTabView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AppCore
import AnkiKit
import BrowseFeature
import DecksFeature
import ReaderFeature
import SettingsFeature
import StatsFeature
import SubjectsFeature
import SwiftUI
import Theme
import SyncFeature

/// The app's top level. The tab bar stays a bar: Library, Subjects, Browse and
/// Settings have a list at the side, and a second sidebar would stand next to
/// it. Each tab owns its navigation. Side effects go to the host through closures and
/// `\.startSync`, so this view holds no I/O or sync state.
///
/// `refreshID` is *handed to* the tabs that reload from it, not applied as an
/// `.id()`: that would discard each tab's scroll position, search text and
/// pushed pages. Library and Browse reload from `CollectionStore` instead.
struct MainTabView: View {
    let refreshID: UUID
    let showReaderTab: Bool
    let onImport: () -> Void
    let onStudy: (DeckID) -> Void

    @Environment(\.startSync) private var startSync

    private enum MainTab: Hashable {
        case library, subjects, browse, read, stats, settings
    }

    @State private var selection: MainTab = .library
    /// A deck whose cards the library asked to show.
    @State private var browseRequest: DeckInfo?

    var body: some View {
        TabView(selection: $selection) {
            Tab(L("Library"), systemImage: "rectangle.stack", value: MainTab.library) {
                LibraryView(
                    onSwitchProfile: { await switchProfile(to: $0) },
                    onSync: { startSync() },
                    onImport: onImport,
                    onStudy: onStudy,
                    onShowCards: { deck in
                        browseRequest = deck
                        selection = .browse
                    }
                )
            }
            Tab(L("Subjects"), systemImage: "folder", value: MainTab.subjects) {
                SubjectsView(onStudy: onStudy)
            }
            Tab(L("Browse"), systemImage: "rectangle.and.text.magnifyingglass", value: MainTab.browse) {
                BrowseView(deckRequest: $browseRequest)
            }
            if showReaderTab {
                Tab(L("Read"), systemImage: "book", value: MainTab.read) {
                    NavigationStack {
                        ReaderLibraryView(refreshID: refreshID)
                    }
                }
            }
            Tab(L("Stats"), systemImage: "chart.bar", value: MainTab.stats) {
                NavigationStack {
                    StatsDashboardView(refreshID: refreshID)
                }
            }
            Tab(L("Settings"), systemImage: "gearshape", value: MainTab.settings) {
                SettingsView(onSwitchProfile: { await switchProfile(to: $0) })
            }
        }
        .tabViewStyle(.tabBarOnly)
        .background {
            Button(L("Settings")) { selection = .settings }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}
