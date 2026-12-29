//
//  HomeView.swift
//  SubjectsFeature
//

package import AnkiKit
import AppCore
import AppShared
import DecksFeature
package import SwiftUI
import Theme
import UI

/// The first screen: what was open last, what there is to do today, what
/// someone can begin, and the folders.
package struct HomeView: View {
    private let store: FolderStore
    private let onStudy: (DeckID) -> Void
    private let onOpenFolder: (Subject) -> Void
    private let onPlan: () -> Void
    private let onUnsorted: () -> Void
    private let onStorage: () -> Void
    /// Where these have no place of their own.
    private let onSettings: (() -> Void)?
    private let onSearch: (() -> Void)?
    private let onTrash: (() -> Void)?
    private let onPutAway: (() -> Void)?

    @State private var model = HomeModel()
    @State private var lastOpened: [LastOpened] = []
    /// For the first day, when nothing was open yet.
    @State private var beginning: LastOpened?
    @State private var inside: [Subject.ID: FolderInside] = [:]
    @State private var opened: DocumentModel?
    @State private var planned: PlannedExam?
    @State private var error: String?
    @State private var writes = false
    /// It opens when the sheet is gone: only one thing can cover the screen.
    @State private var made: DocumentModel?
    @State private var showsHowTo = false
    @State private var isAlmostFull = false
    /// For the greeting.
    @State private var now = Date.now
    /// Two things fit beside each other.
    @State private var isWide = false
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    package init(
        store: FolderStore, onStudy: @escaping (DeckID) -> Void,
        onOpenFolder: @escaping (Subject) -> Void,
        onPlan: @escaping () -> Void, onUnsorted: @escaping () -> Void,
        onStorage: @escaping () -> Void, onPutAway: (() -> Void)? = nil,
        onSettings: (() -> Void)? = nil, onSearch: (() -> Void)? = nil, onTrash: (() -> Void)? = nil
    ) {
        self.store = store
        self.onStudy = onStudy
        self.onOpenFolder = onOpenFolder
        self.onPlan = onPlan
        self.onUnsorted = onUnsorted
        self.onStorage = onStorage
        self.onPutAway = onPutAway
        self.onSettings = onSettings
        self.onSearch = onSearch
        self.onTrash = onTrash
    }

    /// The numbers depend on the cards and on the settings of the folders.
    private struct LoadKey: Equatable {
        let generation: Int
        let folders: [Subject]
        let settings: [Subject.ID: SubjectSettings]
        /// More free days are more cards on all others.
        let free: Set<Int>
    }

    package var body: some View {
        ScrollView {
            content
                .padding(.horizontal, isWide ? AmgiSpacing.xxl + AmgiSpacing.sm : AmgiSpacing.cardInset)
                .padding(.bottom, AmgiSpacing.xxl)
                .frame(maxWidth: 1160)
                .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 760 } action: { isWide = $0 }
        .background(palette.background)
        // The greeting is the title. This one is for the button that goes back.
        .navigationTitle(L("Home"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbar {
            if let onSettings {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Settings"), systemImage: "gearshape", action: onSettings)
                        .accessibilityIdentifier("home.settings")
                }
            }
            if let onSearch {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("Search"), systemImage: "magnifyingglass", action: onSearch)
                        .accessibilityIdentifier("home.search")
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload() }
        }
        .onChange(of: store.moves) { look() }
        .onChange(of: store.active) { look() }
        .task(id: LoadKey(generation: model.generation, folders: store.active, settings: store.settings, free: store.plan.days.freeOffsets())) {
            await load()
        }
        .takesPDFs(L("Add a Lecture")) { dragged in
            Task {
                for one in dragged {
                    await SharedFiles.shared.take(one)
                    SharedFiles.remove(one)
                }
            }
        }
        .covers(with: $opened, onClose: reload, onStudy: onStudy)
        .sheet(isPresented: $writes, onDismiss: wrote) { QuickNoteSheet(store: store) { made = $0 } }
        .plannedExam($planned, store: store, onStudy: onStudy)
        .sheet(isPresented: $showsHowTo) { HowThingsWorkSheet() }
        .subjectError($error)
        .planError(store.plan)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xl + AmgiSpacing.xs) {
            HomeHead(now: now)
            if isAlmostFull { StorageHint(onOpen: onStorage) }
            ForEach(ExamMoment.all(store.active.map { ($0, store.settings(of: $0)) })) { moment in
                ExamMomentCard(
                    moment: moment, store: store, onStudy: onStudy, onOpenFolder: onOpenFolder,
                    onOpen: { file, subject in perform { opened = try store.open(file, of: subject) } }
                )
            }
            if let away = model.away {
                WelcomeBack(away: away, free: store.plan.days.freeOffsets(), exam: nextExam, store: store)
            }
            if let item = lastOpened.first ?? beginning {
                KeepGoing(item: item, tint: store.tint(of: item.subject), isNew: lastOpened.isEmpty, isWide: isWide) {
                    perform { opened = try store.open(item.file, of: item.subject) }
                }
            }
            begin
            folders
            if lastOpened.count > 1 { recentFiles }
            if let onPutAway, !store.putAway.isEmpty {
                quiet(L("Put Away: \(L("\(store.putAway.count) folders"))"), "archivebox", onPutAway)
                    .accessibilityIdentifier("home.putAway")
            }
            if let onTrash, store.trashCount > 0 {
                quiet(L("Trash"), "trash", onTrash).accessibilityIdentifier("home.trash")
            }
        }
    }

    private func quiet(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .foregroundStyle(palette.textSecondary)
            .frame(minHeight: 44)
    }

    private func wrote() {
        reload()
        if let made { opened = made }
        made = nil
    }

    private func open(_ task: PlanTask) {
        perform {
            planned = try store.plannedExam(task)
            if planned == nil { opened = try store.open(task) }
        }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }

    /// Counted from today.
    private var nextExam: Int? { store.examDays.map { StudyDay.today().days(to: $0) }.filter { $0 > 0 }.min() }

    private func load() async {
        await model.load(folders: store.active, settings: store.settings, free: store.plan.days.freeOffsets())
    }

    private func reload() {
        now = .now
        isAlmostFull = StorageUse.freeSpace().map { $0 < StorageUse.tight } ?? false
        store.load()
        look()
    }

    private func look() {
        lastOpened = LastOpened.load(from: store)
        beginning = lastOpened.isEmpty ? LastOpened.first(in: store) : nil
        inside = Dictionary(uniqueKeysWithValues: store.active.map { ($0.id, FolderInside($0, in: store)) })
    }

    // MARK: Today and new things

    /// What there is to do, beside what someone can begin.
    private var begin: some View {
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: AmgiSpacing.xxl + AmgiSpacing.xs))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: AmgiSpacing.xl))
        return layout {
            TodayPanel(store: store, model: model, onStudy: onStudy, onOpen: open, onPlan: onPlan) { Task { await load() } }
            StartButtons(store: store, onNote: { writes = true }) { kind, subject in
                store.wish = .init(folder: subject.id, kind: kind)
                onOpenFolder(subject)
            }
            .frame(maxWidth: isWide ? 440 : .infinity)
        }
    }

    // MARK: Folders

    private var folders: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ShelfTitle(title: L("Folders")) {
                if !store.active.isEmpty {
                    Button(L("New Folder…")) { store.startNew() }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home.newFolder")
                }
            }
            if store.active.isEmpty {
                ContentUnavailableView {
                    Label(L("No Folders Yet"), systemImage: "folder")
                } description: {
                    Text("A folder keeps the slides, the notes and the cards of one subject together.", bundle: .module)
                } actions: {
                    Button(L("New Folder…")) { store.startNew() }
                        .buttonStyle(.amgiProminent)
                    Button(L("How Things Work")) { showsHowTo = true }
                        .accessibilityIdentifier("home.howto")
                }
            } else {
                HomeGrid(isList: isNarrow, width: BookCover.width, isFixed: true) {
                    ForEach(store.active) { subject in
                        folder(subject)
                        if isNarrow, subject.id != store.active.last?.id || store.unsortedCount > 0 { HomeRowDivider() }
                    }
                    if store.unsortedCount > 0 {
                        Button(action: onUnsorted) { UnsortedTile(count: store.unsortedCount, isRow: isNarrow) }
                            .buttonStyle(.pressScale)
                    }
                }
            }
        }
    }

    /// Rows instead of tiles: on an iPhone, in a narrow window, and with
    /// very large letters.
    private var isNarrow: Bool { sizeClass == .compact || typeSize.isAccessibilitySize }

    private func folder(_ subject: Subject) -> some View {
        Button { onOpenFolder(subject) } label: {
            FolderTile(
                subject: subject, settings: store.settings(of: subject), inside: inside[subject.id],
                goal: model.goals[subject.id], isRow: isNarrow, hasMenu: true
            )
        }
        .buttonStyle(.pressScale)
        .contextMenu { FolderMenuItems(store: store, subject: subject) }
        .overlay(alignment: isNarrow ? .trailing : .topTrailing) {
            MoreMenu(for: subject.name) { FolderMenuItems(store: store, subject: subject) }
                .accessibilityIdentifier("home.more.\(subject.name)")
                // Beside the first line below the cover.
                .padding(.top, isNarrow ? 0 : BookCover.height + AmgiSpacing.xxs)
                .offset(x: isNarrow ? 0 : AmgiSpacing.md)
        }
    }

    // MARK: Last opened

    /// The first of them is at the top already.
    private var recentFiles: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ShelfTitle(title: L("Last Opened"))
            HomeGrid(isList: isNarrow, width: 180) {
                ForEach(lastOpened.dropFirst()) { item in
                    Button { perform { opened = try store.open(item.file, of: item.subject) } } label: {
                        LastOpenedTile(item: item, isRow: isNarrow)
                    }
                    .buttonStyle(.pressScale)
                    if isNarrow, item.id != lastOpened.last?.id { HomeRowDivider() }
                }
            }
        }
    }
}
