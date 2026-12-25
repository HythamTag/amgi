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

/// The first screen: what is due today, the folders, and what was open last.
package struct HomeView: View {
    private let store: FolderStore
    private let onStudy: (DeckID) -> Void
    private let onOpenFolder: (Subject) -> Void
    private let onImportDeck: () -> Void
    private let onPlan: () -> Void
    private let onUnsorted: () -> Void
    private let onStorage: () -> Void
    /// Where Settings and the Trash have no place of their own.
    private let onSettings: (() -> Void)?
    private let onSearch: (() -> Void)?
    private let onTrash: (() -> Void)?
    private let onPutAway: () -> Void

    @State private var model = HomeModel()
    @State private var lastOpened: [LastOpened] = []
    @State private var opened: DocumentModel?
    @State private var planned: PlannedExam?
    @State private var error: String?
    @State private var newTask: PlanTaskDraft?
    @State private var writes = false
    @State private var showsHowTo = false
    @State private var numbers = PlanNumbers()
    @State private var isAlmostFull = false
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    package init(
        store: FolderStore, onStudy: @escaping (DeckID) -> Void,
        onOpenFolder: @escaping (Subject) -> Void, onImportDeck: @escaping () -> Void,
        onPlan: @escaping () -> Void, onUnsorted: @escaping () -> Void,
        onStorage: @escaping () -> Void, onPutAway: @escaping () -> Void,
        onSettings: (() -> Void)? = nil, onSearch: (() -> Void)? = nil, onTrash: (() -> Void)? = nil
    ) {
        self.store = store
        self.onStudy = onStudy
        self.onOpenFolder = onOpenFolder
        self.onImportDeck = onImportDeck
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
            VStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                if isAlmostFull { StorageHint(onOpen: onStorage) }
                ForEach(ExamMoment.all(store.active.map { ($0, store.settings(of: $0)) })) { moment in
                    ExamMomentCard(
                        moment: moment, store: store, onStudy: onStudy, onOpenFolder: onOpenFolder,
                        onOpen: { file, subject in perform { opened = try store.open(file, of: subject) } }
                    )
                }
                today
                if let away = model.away {
                    WelcomeBack(away: away, free: store.plan.days.freeOffsets(), exam: nextExam, store: store)
                }
                TodayTasks(store: store, onOpen: open, onPlan: onPlan)
                folders
                if !lastOpened.isEmpty { recentFiles }
                if !store.putAway.isEmpty {
                    Button(L("Put Away: \(L("\(store.putAway.count) folders"))"), systemImage: "archivebox", action: onPutAway)
                        .foregroundStyle(palette.textSecondary)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home.putAway")
                }
                if let onTrash, store.trashCount > 0 {
                    Button(L("Trash"), systemImage: "trash", action: onTrash)
                        .foregroundStyle(palette.textSecondary)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home.trash")
                }
            }
            .padding(.horizontal, AmgiSpacing.xl)
            .padding(.vertical, AmgiSpacing.lg)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .navigationTitle(L("Home"))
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
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Quick Note"), systemImage: "square.and.pencil") { writes = true }
                    .accessibilityIdentifier("home.quick")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(L("Something to Do…"), systemImage: "checklist") { newTask = .new(on: .today()) }
                    Button(L("New Folder…"), systemImage: "folder.badge.plus") { store.startNew() }
                    Button(L("Import Cards…"), systemImage: "square.and.arrow.down", action: onImportDeck)
                } label: {
                    Label(L("New"), systemImage: "plus")
                }
                .accessibilityIdentifier("home.new")
            }
        }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reload() }
        }
        .onChange(of: store.moves) { lastOpened = LastOpened.load(from: store) }
        .task(id: LoadKey(generation: model.generation, folders: store.active, settings: store.settings, free: store.plan.days.freeOffsets())) {
            await model.load(folders: store.active, settings: store.settings, free: store.plan.days.freeOffsets())
        }
        .covers(with: $opened, onClose: reload, onStudy: onStudy)
        .sheet(isPresented: $writes, onDismiss: reload) { QuickNoteSheet(store: store) }
        .plannedExam($planned, store: store, onStudy: onStudy)
        .sheet(isPresented: $showsHowTo) { HowThingsWorkSheet() }
        .sheet(item: $newTask) { TaskSheet(store: store, numbers: numbers, draft: $0) }
        .subjectError($error)
        .planError(store.plan)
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

    private func reload() {
        isAlmostFull = StorageUse.freeSpace().map { $0 < StorageUse.tight } ?? false
        store.load()
        lastOpened = LastOpened.load(from: store)
    }

    // MARK: Today

    @ViewBuilder
    private var today: some View {
        if let message = model.error {
            ContentUnavailableView {
                Label(L("Couldn't Load Your Cards"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) {
                    Task { await model.load(folders: store.active, settings: store.settings, free: store.plan.days.freeOffsets()) }
                }
            }
        } else if model.hasLoaded {
            hero
        } else {
            RoundedRectangle(cornerRadius: AmgiRadius.hero)
                .fill(palette.surface)
                .frame(height: 120)
                .overlay { ProgressView() }
        }
    }

    private var hero: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.xl) {
                heroText.fixedSize()
                Spacer(minLength: AmgiSpacing.lg)
                studyButton.fixedSize()
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                heroText
                studyButton
            }
        }
        .padding(AmgiSpacing.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.accentFill, in: .rect(cornerRadius: AmgiRadius.hero))
    }

    private var heroText: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Text(model.due.isEmpty ? L("All done") : L("\(model.cards) cards today"))
                .amgiFont(.displayHero)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home.today")
            if let detail {
                Text(detail).amgiFont(.body)
            }
        }
        .foregroundStyle(palette.onAccent)
    }

    private var detail: String? {
        if store.plan.days.free.contains(.today()) { return L("This is a free day. What is left waits for you.") }
        if model.due.isEmpty { return L("Nothing is due. New cards come tomorrow.") }
        return model.minutes.map { L("About \($0) minutes") }
    }

    /// One tap for the nearest exam; the menu has all the others.
    @ViewBuilder
    private var studyButton: some View {
        if let next = model.due.first {
            HStack(spacing: AmgiSpacing.sm) {
                Button { onStudy(next.id) } label: {
                    Label(L("Study \(next.name)"), systemImage: "play.fill")
                        .lineLimit(1)
                        .heroButton()
                }
                .accessibilityIdentifier("home.study")
                if model.due.count > 1 {
                    Menu {
                        ForEach(model.due) { due in
                            Button { onStudy(due.id) } label: {
                                Text(verbatim: "\(due.name)  \(due.cards)")
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .heroButton()
                            .accessibilityLabel(L("Study something else"))
                    }
                    .accessibilityIdentifier("home.study.menu")
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Folders

    private var folders: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            header(L("Folders"))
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
                HomeGrid(isList: isNarrow, width: 170) {
                    ForEach(store.active) { subject in
                        folder(subject)
                        if isNarrow, subject.id != store.active.last?.id || store.unsortedCount > 0 { HomeRowDivider() }
                    }
                    if store.unsortedCount > 0 {
                        Button(action: onUnsorted) { UnsortedTile(count: store.unsortedCount, isRow: isNarrow) }
                            .buttonStyle(.plain)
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
                subject: subject, settings: store.settings(of: subject), due: model.dueByFolder[subject.id] ?? 0,
                hasDeck: model.hasDeck.contains(subject.id), progress: model.progress[subject.id], goal: model.goals[subject.id],
                isRow: isNarrow
            )
        }
        .buttonStyle(.plain)
        .contextMenu { FolderMenuItems(store: store, subject: subject) }
    }

    // MARK: Last opened

    private var recentFiles: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            header(L("Last Opened"))
            HomeGrid(isList: isNarrow, width: 200) {
                ForEach(lastOpened) { item in
                    Button {
                        do {
                            opened = try store.open(item.file, of: item.subject)
                        } catch {
                            self.error = error.localizedDescription
                        }
                    } label: {
                        LastOpenedTile(item: item, isRow: isNarrow)
                    }
                    .buttonStyle(.plain)
                    if isNarrow, item.id != lastOpened.last?.id { HomeRowDivider() }
                }
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .amgiFont(.cardTitle)
            .foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    /// White on the accent colour of the hero.
    func heroButton() -> some View { modifier(HeroButton()) }
}

private struct HeroButton: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.accentFill)
            .padding(.horizontal, AmgiSpacing.lg)
            .frame(minHeight: 48)
            .background(palette.onAccent, in: .capsule)
            .contentShape(.capsule)
    }
}
