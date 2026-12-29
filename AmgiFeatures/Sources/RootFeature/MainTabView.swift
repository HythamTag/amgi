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

/// The app's top level: on iPad a menu at the side with the folders, on
/// iPhone a bar at the bottom. Each place owns its navigation. Side effects go
/// to the host through closures and `\.startSync`, so this view holds no I/O or
/// sync state.
///
/// `refreshID` is *handed to* the places that reload from it, not applied as
/// an `.id()`: that would discard each one's scroll position, search text and
/// pushed pages. Home and Cards reload from `CollectionStore`.
struct MainTabView: View {
    let refreshID: UUID
    let showReaderTab: Bool
    let onImport: () -> Void
    let onStudy: (DeckID) -> Void

    @Environment(\.startSync) private var startSync
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.palette) private var palette
    @Dependency(\.collectionStore) private var collection

    private enum Place: Hashable {
        case search, home, plan, cards, read, settings
        case folder(Subject.ID)
        /// Quick notes without a folder.
        case unsorted, putAway, trash

        var tab: Place { if case .folder = self { .folder("") } else { self } }
    }

    @State private var selection: Place = .home
    @State private var cardsPath = NavigationPath()
    @State private var planPath = NavigationPath()
    /// How often each place started again. What it had open goes with it.
    @State private var starts: [Place: Int] = [:]
    /// A deck whose cards another screen asked to show.
    @State private var browseRequest: DeckInfo?
    @State private var folders = FolderStore()
    @State private var menu = SideMenu()
    @State private var lastFolder: Subject.ID?
    /// On iPhone folders open on top of Home, and decks on top of those.
    @State private var homePath = NavigationPath()
    @State private var lastHomeFolder: Subject?
    @State private var showsSettings = false
    @State private var settingsRequest: SettingsRequest?
    @AppStorage(StudyReminder.key) private var reminder = Data()
    /// What the exam plans were made with last.
    @State private var plannedLectures: [Subject.ID: ComingLectures]?

    var body: some View {
        SideMenuLayout(menu: menu, hasMenu: hasMenu) { menuRows } page: { places }
        .folderQuestions(folders) { folder, old in
            if sizeClass == .compact, !homePath.isEmpty, folders.putAway.contains(folder) { return openExtra(.putAway) }
            // A new folder opens; a renamed one stays open.
            if old == nil || selection == .folder(old ?? "") || homeFolder?.id == old { open(folder) }
        }
        .sheet(isPresented: $showsSettings) { settings { showsSettings = false } }
        .sharedFiles(store: folders, onOpen: open)
        .onAppear {
            folders.load()
            StrayKeyboard.watch()
        }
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
        .onChange(of: selection) { _, new in if case .folder(let id) = new { lastFolder = id } }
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
            Button(L("Sync")) { startSync() }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
            if hasMenu {
                Button(L("Show Menu")) { menu.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    private var home: some View {
        NavigationStack(path: $homePath) {
            HomeView(
                store: folders, onStudy: onStudy, onOpenFolder: open,
                onPlan: { selection = .plan }, onUnsorted: { openExtra(.unsorted) },
                onStorage: {
                    settingsRequest = .storage
                    openSettings()
                },
                onPutAway: sizeClass == .compact ? { openExtra(.putAway) } : nil,
                onSettings: sizeClass == .compact ? { openSettings() } : nil,
                onSearch: sizeClass == .compact ? { openExtra(.search) } : nil,
                onTrash: sizeClass == .compact ? { openExtra(.trash) } : nil
            )
            .sideMenuButton()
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
        case .search: SearchView(store: folders, actions: deckActions, onOpenFolder: open)
        case .unsorted: UnsortedView(store: folders, onStudy: onStudy)
        case .putAway: PutAwayView(store: folders) { folderPage($0).sideMenuButton() }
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

    // MARK: - Places

    private var hasMenu: Bool { sizeClass != .compact }

    /// All folders share one tab, so that a new one needs none of its own.
    private var tab: Binding<Place> {
        Binding(get: { selection.tab }, set: { if $0 != selection.tab { selection = $0 } })
    }

    /// The tabs keep each place as it was left. On iPad nobody sees their bar.
    private var places: some View {
        TabView(selection: tab) {
            // On iPhone Search is a button on Home.
            if hasMenu {
                Tab(L("Search"), systemImage: "magnifyingglass", value: Place.search) {
                    place { NavigationStack { extraPage(.search).sideMenuButton() }.id(starts[.search]) }
                }
            }
            Tab(L("Home"), systemImage: "house", value: Place.home) { place { home } }
            Tab(L("Plan"), systemImage: "calendar", value: Place.plan) {
                place {
                    NavigationStack(path: $planPath) {
                        PlanAndProgress(store: folders, actions: deckActions) { StatsDashboardView(refreshID: refreshID) }.sideMenuButton()
                    }
                }
            }
            Tab(L("Cards"), systemImage: "rectangle.stack", value: Place.cards) {
                place {
                    LibraryView(
                        path: $cardsPath,
                        onSwitchProfile: { await switchProfile(to: $0) },
                        onSync: { startSync() },
                        onImport: onImport,
                        actions: deckActions
                    ) {
                        BrowseView(deckRequest: $browseRequest, onStudy: onStudy)
                    }
                }
            }
            if showReaderTab {
                Tab(L("Read"), systemImage: "book", value: Place.read) {
                    place { NavigationStack { ReaderLibraryView(refreshID: refreshID).sideMenuButton() } }
                }
            }
            // On iPhone Settings is a button on Home.
            if hasMenu { menuPlaces }
        }
        .tabViewStyle(.tabBarOnly)
    }

    /// What only the menu at the side leads to.
    @TabContentBuilder<Place>
    private var menuPlaces: some TabContent<Place> {
        Tab(L("Settings"), systemImage: "gearshape", value: Place.settings) { place { settings(onDone: nil) } }
        Tab(L("Folders"), systemImage: "folder", value: Place.folder("")) {
            place {
                ZStack {
                    // With nothing here, the bar would come back for a moment
                    // that does not end.
                    palette.background.ignoresSafeArea()
                    if let openFolder {
                        NavigationStack { folderPage(openFolder).sideMenuButton() }
                            .id([openFolder.id, "\(starts[.folder(openFolder.id)] ?? 0)"])
                    }
                }
            }
        }
        Tab(L("Not Sorted"), systemImage: "tray", value: Place.unsorted) {
            place { NavigationStack { extraPage(.unsorted).sideMenuButton() } }
        }
        Tab(L("Put Away"), systemImage: "archivebox", value: Place.putAway) {
            place { NavigationStack { extraPage(.putAway).sideMenuButton() }.id(starts[.putAway]) }
        }
        Tab(L("Trash"), systemImage: "trash", value: Place.trash) {
            place { NavigationStack { extraPage(.trash).sideMenuButton() } }
        }
    }

    /// The menu has all places, so a bar with some of them would only confuse.
    private func place(@ViewBuilder _ page: () -> some View) -> some View {
        page().toolbarVisibility(hasMenu ? .hidden : .automatic, for: .tabBar)
    }

    /// The folder that is open, or was open last.
    private var openFolder: Subject? {
        let id = if case .folder(let id) = selection { id } else { lastFolder }
        return folders.active.first { $0.id == id }
    }

    // MARK: - Menu

    private var menuRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(L("Hide Menu"), systemImage: "sidebar.leading") { menu.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .hoverEffect(.highlight)
                    .accessibilityIdentifier("menu.hide")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AmgiSpacing.md)
            ScrollView {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    row(L("Search"), "magnifyingglass", .search)
                    row(L("Home"), "house", .home)
                    row(L("Plan and Progress"), "calendar", .plan, id: "menu.Plan")
                    row(L("Cards"), "rectangle.stack", .cards)
                    if showReaderTab { row(L("Read"), "book", .read) }
                    folderRows
                }
                .padding(.horizontal, AmgiSpacing.md)
                .padding(.bottom, AmgiSpacing.lg)
            }
            Divider()
            VStack(spacing: AmgiSpacing.xxs) {
                row(L("Trash"), "trash", .trash)
                row(L("Settings"), "gearshape", .settings)
                SyncMenuRow()
            }
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.sm)
        }
    }

    @ViewBuilder
    private var folderRows: some View {
        HStack {
            Text("Folders", bundle: .module)
                .textCase(.uppercase)
                .amgiFont(.overline)
                .foregroundStyle(palette.textTertiary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(L("New Folder…"), systemImage: "plus") {
                menu.close()
                folders.startNew()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(palette.accent)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .hoverEffect(.highlight)
            .accessibilityIdentifier("menu.newFolder")
        }
        .padding(.leading, AmgiSpacing.md)
        .padding(.top, AmgiSpacing.md)
        ForEach(folders.active) { subject in
            row(subject.name, "folder.fill", .folder(subject.id), book: folders.tint(of: subject))
                .contextMenu { FolderMenuItems(store: folders, subject: subject) }
        }
        // Only while there is something in it.
        if folders.unsortedCount > 0 || selection == .unsorted {
            row(L("Not Sorted"), "tray", .unsorted, count: folders.unsortedCount)
        }
        if !folders.putAway.isEmpty { row(L("Put Away"), "archivebox", .putAway) }
    }

    private func row(
        _ title: String, _ symbol: String, _ place: Place, id: String? = nil, book: FolderTint? = nil, count: Int = 0
    ) -> some View {
        SideMenuRow(title: title, symbol: symbol, book: book, count: count, isChosen: selection == place, id: id) {
            if selection == place { goToFirstPage(of: place) }
            selection = place
            menu.close()
        }
    }

    /// As in a bar at the bottom: the button of the open place leads back to
    /// where it begins.
    private func goToFirstPage(of place: Place) {
        switch place {
        case .home: homePath = NavigationPath()
        case .cards: cardsPath = NavigationPath()
        case .plan: planPath = NavigationPath()
        case .settings: settingsRequest = .list
        default: starts[place, default: 0] += 1
        }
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
            days: { folders.plan.days }, tint: { folders.tint(of: $0) }, importDeck: onImport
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
        cardsPath = NavigationPath([LibraryPlace.allCards])
        selection = .cards
    }

    /// A folder can go here, in the Files app or by a new name.
    private func leaveMissingFolders(_ now: [Subject]) {
        if let homeFolder, !now.contains(homeFolder) { homePath = NavigationPath() }
        if case .folder(let id) = selection, !now.contains(where: { $0.id == id }) { selection = .home }
        if selection == .putAway, folders.putAway.isEmpty { selection = .home }
    }
}
