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
import Dependencies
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
    @Environment(\.scenePhase) private var scenePhase
    @Dependency(\.collectionStore) private var collection

    private enum Place: Hashable {
        case search, home, plan, decks, cards, read, stats, settings
        case folder(Subject.ID)
        /// Quick notes without a folder.
        case unsorted, putAway, trash
    }

    @State private var selection: Place = .home
    /// A deck whose cards another screen asked to show.
    @State private var browseRequest: DeckInfo?
    @State private var folders = FolderStore()
    /// On iPhone folders open on top of Home, and decks on top of those.
    @State private var homePath = NavigationPath()
    @State private var lastHomeFolder: Subject?
    @State private var showsSettings = false
    @State private var settingsRequest: SettingsRequest?
    @AppStorage(StudyReminder.key) private var reminder = Data()
    /// What the exam plans were made with last.
    @State private var plannedLectures: [Subject.ID: ComingLectures]?

    var body: some View {
        TabView(selection: $selection) {
            // On iPhone it is a button on Home.
            if sizeClass != .compact {
                Tab(L("Search"), systemImage: "magnifyingglass", value: Place.search) {
                    NavigationStack { extraPage(.search) }
                }
            }
            Tab(L("Home"), systemImage: "house", value: Place.home) { home }
            Tab(L("Plan"), systemImage: "calendar", value: Place.plan) {
                NavigationStack { PlanView(store: folders, onStudy: onStudy) }
            }
            Tab(L("Decks"), systemImage: "rectangle.stack", value: Place.decks) {
                LibraryView(
                    onSwitchProfile: { await switchProfile(to: $0) },
                    onSync: { startSync() },
                    onImport: onImport,
                    actions: deckActions
                )
            }
            Tab(L("All Cards"), systemImage: "rectangle.and.text.magnifyingglass", value: Place.cards) {
                BrowseView(deckRequest: $browseRequest, onStudy: onStudy)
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
                    StatsOverview(store: folders, actions: deckActions) { StatsDashboardView(refreshID: refreshID) }
                }
            }
            // On iPhone five places fit; Settings is a button on Home there.
            if sizeClass != .compact {
                Tab(L("Settings"), systemImage: "gearshape", value: Place.settings) { settings(onDone: nil) }
                folderSection
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .defaultAdaptableTabBarPlacement(.sidebar)
        .folderQuestions(folders) { folder, old in
            if sizeClass == .compact, !homePath.isEmpty, folders.putAway.contains(folder) { return openExtra(.putAway) }
            // A new folder opens; a renamed one stays open.
            if old == nil || selection == .folder(old ?? "") || homeFolder?.id == old { open(folder) }
        }
        .sheet(isPresented: $showsSettings) { settings { showsSettings = false } }
        .onAppear { folders.load() }
        .task(id: ExamPlansKey(
            generation: collection.generation, exams: folders.examPlansKey, free: folders.plan.days.free,
            lectures: folders.lecturesKey, isActive: scenePhase == .active
        )) {
            guard scenePhase == .active else { return }
            await FreeDayCards().move(folders.plan.days, exams: folders.examDays)
            let lectures = folders.lecturesKey
            await ExamPlans().refresh(
                exam: { folders.ownExam(of: $0) }, lectures: { folders.lectures(of: $0) }, days: folders.plan.days,
                always: plannedLectures.map { $0 != lectures } ?? false
            )
            plannedLectures = lectures
        }
        .task(id: RemindersKey(
            reminder: reminder, generation: collection.generation, days: folders.plan.days, exams: folders.reminderExams,
            isActive: scenePhase == .active
        )) {
            await StudyReminders().plan(StudyReminder(data: reminder), days: folders.plan.days, exams: folders.reminderExams)
        }
        .onChange(of: folders.active) { _, now in leaveMissingFolders(now) }
        .onChange(of: sizeClass) { _, new in
            // The sidebar with the folders is gone, but not the open folder.
            guard new == .compact else { return }
            if case .folder(let id) = selection {
                selection = .home
                if let folder = folders.subjects.first(where: { $0.id == id }) { showOnHome(folder) }
            } else if let extra = Extra.allCases.first(where: { $0.place == selection }) {
                selection = .home
                openExtra(extra)
            } else if selection == .settings {
                selection = .home
                showsSettings = true
            }
        }
        .background {
            Button(L("Settings"), action: openSettings)
                .keyboardShortcut(",", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
            Button(L("Search")) { openExtra(.search) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private var home: some View {
        NavigationStack(path: $homePath) {
            HomeView(
                store: folders, onStudy: onStudy, onOpenFolder: open, onImportDeck: onImport,
                onPlan: { selection = .plan }, onUnsorted: { openExtra(.unsorted) },
                onStorage: {
                    settingsRequest = .storage
                    openSettings()
                },
                onPutAway: { openExtra(.putAway) },
                onSettings: sizeClass == .compact ? { openSettings() } : nil,
                onSearch: sizeClass == .compact ? { openExtra(.search) } : nil,
                onTrash: sizeClass == .compact ? { openExtra(.trash) } : nil
            )
            .navigationDestination(for: Subject.self) { folderPage($0) }
            .navigationDestination(for: Extra.self) { extraPage($0) }
        }
    }

    /// On iPhone they open on top of Home, as the folders do.
    private enum Extra: Hashable, CaseIterable {
        case search, unsorted, putAway, trash

        var place: Place {
            switch self {
            case .search: .search
            case .unsorted: .unsorted
            case .putAway: .putAway
            case .trash: .trash
            }
        }
    }

    @ViewBuilder
    private func extraPage(_ extra: Extra) -> some View {
        switch extra {
        case .search: SearchView(store: folders, onStudy: onStudy)
        case .unsorted: UnsortedView(store: folders, onStudy: onStudy)
        case .putAway: PutAwayView(store: folders)
        case .trash: TrashView(store: folders)
        }
    }

    private func openExtra(_ extra: Extra) {
        guard sizeClass == .compact else { return selection = extra.place }
        selection = .home
        lastHomeFolder = nil
        homePath = NavigationPath([extra])
    }

    private func settings(onDone: (() -> Void)?) -> some View {
        SettingsView(store: folders, request: $settingsRequest, onSwitchProfile: { await switchProfile(to: $0) }, onDone: onDone)
    }

    private func openSettings() {
        if sizeClass == .compact { showsSettings = true } else { selection = .settings }
    }

    @TabContentBuilder<Place>
    private var folderSection: some TabContent<Place> {
        TabSection {
            ForEach(folders.active) { subject in
                Tab(subject.name, systemImage: "folder", value: Place.folder(subject.id)) {
                    NavigationStack { folderPage(subject) }
                }
                .contextMenu { FolderMenuItems(store: folders, subject: subject) }
            }
            Tab(L("Not Sorted"), systemImage: "tray", value: Place.unsorted) {
                NavigationStack { extraPage(.unsorted) }
            }
            .badge(folders.unsortedCount)
            if !folders.putAway.isEmpty {
                Tab(L("Put Away"), systemImage: "archivebox", value: Place.putAway) {
                    NavigationStack {
                        extraPage(.putAway).navigationDestination(for: Subject.self) { folderPage($0) }
                    }
                    // A folder that is open here can come back, or get another name.
                    .id(folders.putAway.map(\.id))
                }
            }
            Tab(L("Trash"), systemImage: "trash", value: Place.trash) {
                NavigationStack { extraPage(.trash) }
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
        SubjectView(subject: subject, store: folders, actions: deckActions)
            .id(subject.id)
    }

    private var deckActions: LibraryActions {
        LibraryActions(
            study: onStudy, showCards: showCards,
            exam: { folders.exam(of: $0) }, setExam: { folders.setExam($1, of: $0) },
            lectures: { folders.lectures(of: $0) }, setLectures: { folders.setLectures(of: $0) },
            days: { folders.plan.days }, importDeck: onImport
        )
    }

    /// The exam plans need a look after a sync, on a new day, and when an exam
    /// or a free day moves.
    private struct ExamPlansKey: Equatable {
        let generation: Int
        let exams: [Subject.ID: Date]
        let free: Set<StudyDay>
        let lectures: [Subject.ID: ComingLectures]
        let isActive: Bool
    }

    /// The number of cards in a reminder is only right until the next round.
    private struct RemindersKey: Equatable {
        let reminder: Data
        let generation: Int
        let days: StudyDays
        let exams: [ReminderExam]
        let isActive: Bool
    }

    private func open(_ subject: Subject) {
        if sizeClass == .compact {
            selection = .home
            showOnHome(subject)
        } else {
            selection = .folder(subject.id)
        }
    }

    private var homeFolder: Subject? { homePath.isEmpty ? nil : lastHomeFolder }

    private func showOnHome(_ folder: Subject) {
        lastHomeFolder = folder
        homePath = NavigationPath([folder])
    }

    private func showCards(_ deck: DeckInfo) {
        browseRequest = deck
        selection = .cards
    }

    /// A folder can go here, in the Files app or by a new name.
    private func leaveMissingFolders(_ now: [Subject]) {
        if let homeFolder, !now.contains(homeFolder) { homePath = NavigationPath() }
        if case .folder(let id) = selection, !now.contains(where: { $0.id == id }) { selection = .home }
        if selection == .putAway, folders.putAway.isEmpty { selection = .home }
    }
}
