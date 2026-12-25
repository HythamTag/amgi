//
//  MainTabView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import AppCore
import AppShared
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

/// The app's top level: on iPad a sidebar with the folders, on iPhone a tab
/// bar. Each place owns its navigation. Side effects go to the host through
/// closures and `\.startSync`, so this view holds no I/O or sync state.
///
/// `refreshID` is *handed to* the places that reload from it, not applied as
/// an `.id()`: that would discard each one's scroll position, search text and
/// pushed pages. Home, Decks and All Cards reload from `CollectionStore`.
struct MainTabView: View {
    let refreshID: UUID
    let showReaderTab: Bool
    let onImport: () -> Void
    let onStudy: (DeckID) -> Void

    @Environment(\.startSync) private var startSync
    @Environment(\.horizontalSizeClass) private var sizeClass

    private enum Place: Hashable {
        case home, decks, cards, read, stats, settings
        case folder(Subject.ID)
    }

    @State private var selection: Place = .home
    /// A deck whose cards another screen asked to show.
    @State private var browseRequest: DeckInfo?
    @State private var folders = FolderStore()
    /// On iPhone folders open on top of Home.
    @State private var homePath: [Subject] = []

    var body: some View {
        TabView(selection: $selection) {
            Tab(L("Home"), systemImage: "house", value: Place.home) { home }
            Tab(L("Decks"), systemImage: "rectangle.stack", value: Place.decks) {
                LibraryView(
                    onSwitchProfile: { await switchProfile(to: $0) },
                    onSync: { startSync() },
                    onImport: onImport,
                    onStudy: onStudy,
                    onShowCards: showCards
                )
            }
            Tab(L("All Cards"), systemImage: "rectangle.and.text.magnifyingglass", value: Place.cards) {
                BrowseView(deckRequest: $browseRequest)
            }
            if showReaderTab {
                Tab(L("Read"), systemImage: "book", value: Place.read) {
                    NavigationStack {
                        ReaderLibraryView(refreshID: refreshID)
                    }
                }
            }
            Tab(L("Stats"), systemImage: "chart.bar", value: Place.stats) {
                NavigationStack {
                    StatsDashboardView(refreshID: refreshID)
                }
            }
            Tab(L("Settings"), systemImage: "gearshape", value: Place.settings) {
                SettingsView(onSwitchProfile: { await switchProfile(to: $0) })
            }
            if sizeClass != .compact { folderSection }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(.sidebar)
        .folderQuestions(folders) { folder, old in
            // A new folder opens; a renamed one stays open.
            if old == nil || selection == .folder(old ?? "") || homePath.contains(where: { $0.id == old }) { open(folder) }
        }
        .onAppear { folders.load() }
        .onChange(of: folders.subjects) { _, now in leaveMissingFolders(now) }
        .onChange(of: sizeClass) { _, new in
            // The sidebar with the folders is gone, but not the open folder.
            if new == .compact, case .folder(let id) = selection {
                selection = .home
                homePath = folders.subjects.filter { $0.id == id }
            }
        }
        .background {
            Button(L("Settings")) { selection = .settings }
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var home: some View {
        NavigationStack(path: $homePath) {
            HomeView(store: folders, onStudy: onStudy, onOpenFolder: open, onImportDeck: onImport)
                .navigationDestination(for: Subject.self) { folderPage($0) }
        }
    }

    @TabContentBuilder<Place>
    private var folderSection: some TabContent<Place> {
        TabSection {
            ForEach(folders.subjects) { subject in
                Tab(subject.name, systemImage: "folder", value: Place.folder(subject.id)) {
                    NavigationStack { folderPage(subject) }
                }
                .contextMenu { FolderMenuItems(store: folders, subject: subject) }
            }
        } header: {
            Text("Folders", bundle: .module)
        }
        .sectionActions {
            Button(L("New Folder…"), systemImage: "plus") { folders.startNew() }
        }
        .defaultVisibility(.hidden, for: .tabBar)
    }

    private func folderPage(_ subject: Subject) -> some View {
        SubjectView(subject: subject, store: folders, onStudy: onStudy, onShowCards: showCards)
            .id(subject.id)
    }

    private func open(_ subject: Subject) {
        if sizeClass == .compact {
            selection = .home
            homePath = [subject]
        } else {
            selection = .folder(subject.id)
        }
    }

    private func showCards(_ deck: DeckInfo) {
        browseRequest = deck
        selection = .cards
    }

    /// A folder can go here, in the Files app or by a new name.
    private func leaveMissingFolders(_ now: [Subject]) {
        homePath.removeAll { !now.contains($0) }
        if case .folder(let id) = selection, !now.contains(where: { $0.id == id }) { selection = .home }
    }
}
