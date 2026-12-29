//
//  SubjectView.swift
//  SubjectsFeature
//

import AnkiClients
package import AnkiKit
import AppShared
package import DecksFeature
import Dependencies
package import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// One folder: its files, and its cards.
package struct SubjectView: View {
    private enum Part: Hashable, CaseIterable {
        case files, cards, practice

        var title: String {
            switch self {
            case .files: L("Files")
            case .cards: L("Cards")
            case .practice: L("Practice")
            }
        }
    }

    private let subject: Subject
    private let store: FolderStore
    private let actions: LibraryActions
    private let forecasts = DeckForecasts()

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var collection
    @State private var part = Part.files
    @State private var contents = SubjectContents()
    @State private var deck: DeckTreeNode?
    @State private var hasLoadedDeck = false
    @State private var opened: DocumentModel?
    @State private var isAdding = false
    /// The file chooser is for a map of another app.
    @State private var isAddingMap = false
    @State private var newNotebook: NotebookKind?
    @State private var picksDeck = false
    @State private var showsSlides = false
    @State private var renamed: SubjectFile?
    @State private var newName = ""
    @State private var planned: PlanTaskDraft?
    @State private var asksForLectures = false
    @State private var arrived: SubjectFile?
    /// A new page can only open when the sheet is gone.
    @State private var afterSheet: (() -> Void)?
    /// Files that may take the place of others, one question after the other.
    @State private var versions: [NewVersion] = []
    @State private var version: NewVersion?
    /// The file chooser is for a new version of this one.
    @State private var replaced: SubjectFile?
    @State private var showsOldVersions = false
    /// The sheet that someone wants to solve on clean pages.
    @State private var solved: SubjectFile?
    /// The lecture that someone wants to study.
    @State private var studied: SubjectFile?
    @State private var makesExam = false
    @State private var exam: ExamRun?
    @State private var examsClosed = 0
    @State private var outlook: ExamOutlook?
    @State private var goal: GoalOutlook?
    /// What was marked in its documents.
    @State private var marks: [(file: SubjectFile, marks: [Mark])] = []
    @State private var showsMarks = false
    /// What there is to watch, by document.
    @State private var videos: [SubjectFile.ID: [LectureVideo]] = [:]
    @State private var numbers = PlanNumbers()
    @State private var error: String?

    package init(subject: Subject, store: FolderStore, actions: LibraryActions) {
        self.subject = subject
        self.store = store
        self.actions = actions
    }

    private var files: SubjectFiles { store.files }
    private var settings: SubjectSettings { store.settings(of: subject) }

    /// The deck changes with the settings and with every sync.
    private struct DeckKey: Equatable {
        let generation: Int
        let deckID: Int64?
    }

    private struct OutlookKey: Equatable {
        let deck: DeckID?
        let generation: Int
        let lectures: ComingLectures?
        let days: StudyDays
    }

    /// In three steps: one would be too much for the compiler.
    package var body: some View {
        sheets
        .alert(
            L("Rename “\(renamed?.name ?? "")”"),
            isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }),
            presenting: renamed
        ) { file in
            TextField(L("Name"), text: $newName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Rename")) { rename(file) }
        }
        .subjectError($error)
    }

    private var sheets: some View {
        parted
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Cards of This Folder")) { connect($0.id, name: $0.name) }
        }
        .sheet(item: $planned) { TaskSheet(store: store, numbers: numbers, draft: $0) }
        .sheet(isPresented: $asksForLectures) {
            ComingLecturesView(deck: deck?.asDeckInfo, exam: settings.examDate, lectures: settings.lectures, days: store.plan.days) {
                store.setLectures($0, of: subject)
            }
        }
        .sheet(item: $arrived, onDismiss: runAfterSheet) { file in
            LectureArrivedSheet(
                store: store, subject: subject, file: file, deck: deck?.asDeckInfo,
                onOpen: { afterSheet = { show(file) } }, onImport: { afterSheet = actions.importDeck }
            )
        }
        .sheet(item: $solved, onDismiss: runAfterSheet) { file in
            ExamStartSheet(file: file, subject: subject, files: files) { run in afterSheet = { exam = run } }
        }
        .sheet(item: $studied, onDismiss: runAfterSheet, content: study)
        .sheet(item: $version, onDismiss: askForVersion) { NewVersionSheet(version: $0, subject: subject, store: store) }
        .sheet(isPresented: $showsMarks, onDismiss: runAfterSheet) {
            FolderMarksSheet(subject: subject, files: files, all: marks) { file, mark in
                afterSheet = {
                    show(file)
                    opened?.show(page: mark.page, rect: mark.rect)
                }
            }
        }
        .sheet(isPresented: $makesExam, onDismiss: runAfterSheet) {
            if let deck {
                CardExamSetup(deck: deck, subject: subject, files: files) { run in afterSheet = { exam = run } }
            }
        }
        .examCover($exam, files: files, onClose: { examsClosed += 1 }, onStudy: actions.study)
        .sheet(isPresented: $showsSlides) { CardsAndSlidesView(subject: subject, store: store) }
        .sheet(item: $newNotebook) { kind in
            NotebookSheet(kind: kind, purpose: .new(folder: subject.name), notebook: kind.paper) { name, notebook in
                perform {
                    let file = kind == .map
                        ? try files.createMap(name, on: notebook, in: subject) : try files.createNotebook(name, notebook, in: subject)
                    opened = try store.open(file, of: subject)
                }
            }
        }
    }

    private func runAfterSheet() {
        afterSheet?()
        afterSheet = nil
    }

    private var parted: some View {
        page
        .partPicker($part, options: Part.allCases, title: \.title)
        .deckPages(actions)
        .toolbar {
            // The page with the cards has its own button.
            if part == .files, let deck, deck.counts.total > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { actions.study(deck.id) } label: {
                        // The bar would show only the symbol of a label.
                        HStack(spacing: AmgiSpacing.xs) {
                            Image(systemName: "play.fill")
                            Text("Study \(deck.counts.total)", bundle: .module)
                        }
                    }
                    .accessibilityIdentifier("subjects.study")
                }
            }
        }
        .onAppear(perform: load)
        .task(id: store.wish) { await grantWish() }
        // A file can go to another folder, and come from one.
        .onChange(of: store.moves) { contents = files.contents(of: subject) }
        .task(id: DeckKey(generation: collection.generation, deckID: settings.deckID)) { await loadDeck() }
        .task(id: OutlookKey(deck: deck?.id, generation: collection.generation, lectures: settings.lectures, days: store.plan.days)) {
            await loadOutlook()
        }
        .onChange(of: scenePhase) { _, phase in
            // The Files app can add PDFs too.
            if phase == .active { load() }
        }
        .fileImporter(
            isPresented: $isAdding, allowedContentTypes: isAddingMap ? [.opml, .xml] : replaced == nil ? [.pdf, .folder] : [.pdf],
            allowsMultipleSelection: !isAddingMap && replaced == nil, onCompletion: isAddingMap ? addMap : add
        )
        .takesPDFs(L("Add to “\(subject.name)”")) { dragged in
            replaced = nil
            add(.success(dragged))
            dragged.forEach(SharedFiles.remove)
        }
        .covers(with: $opened, onClose: load, onStudy: actions.study)
    }

    // MARK: Parts

    @ViewBuilder
    private var page: some View {
        switch part {
        case .files:
            shelves
                .navigationTitle(subject.name)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { addMenu }
                    ToolbarItem(placement: .topBarTrailing) { moreMenu }
                }
        case .practice:
            PracticeView(
                store: store, subject: subject, files: contents.documents + contents.notebooks, deck: deck, changes: examsClosed,
                onNew: { makesExam = true }, onStart: { solved = $0 }, onOpen: { exam = $0 }, onStudy: study, onTest: test,
                onRead: { show($0) }, onStudyDeck: actions.study
            )
        case .cards:
            if let deck {
                DeckPartView(deck: deck.asDeckInfo, title: subject.name, part: .cards, timing: timing)
                    .id(deck.id)
            } else {
                noCards.navigationTitle(subject.name)
            }
        }
    }

    // MARK: Toolbar

    private var addMenu: some View {
        Menu {
            Button(L("PDFs or a Folder…"), systemImage: "doc.badge.plus", action: chooseFiles)
            Section {
                ForEach(NotebookKind.offered) { kind in
                    Button(kind.newItem, systemImage: kind.symbol) { newNotebook = kind }
                }
            }
            Section {
                if contents.documents.count > 1 {
                    Button(L("Map of the Whole Folder"), systemImage: "square.grid.3x3.topleft.filled", action: openFolderMap)
                        .accessibilityIdentifier("subjects.folderMap")
                }
                Button(L("Map From Another App…"), systemImage: "square.and.arrow.down") {
                    isAddingMap = true
                    isAdding = true
                }
            }
        } label: {
            Label(L("Add"), systemImage: "plus")
        }
        .accessibilityIdentifier("subjects.add")
    }

    private var moreMenu: some View {
        Menu {
            Section {
                if deck != nil, !contents.documents.isEmpty {
                    Button(L("Cards and Slides…"), systemImage: "link") { showsSlides = true }
                        .accessibilityIdentifier("subjects.slides")
                }
                Button(L("Choose Deck…"), systemImage: "rectangle.stack") { picksDeck = true }
                if settings.deckID != nil {
                    Button(L("Take Deck Out"), systemImage: "minus.circle") {
                        store.change(subject) {
                            $0.deckID = nil
                            $0.deckName = nil
                        }
                    }
                }
            }
            if settings.examDate != nil {
                Button(L("Lectures Still to Come…"), systemImage: "calendar.badge.clock") { asksForLectures = true }
            }
            FolderMenuItems(store: store, subject: subject)
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("subjects.more")
    }

    // MARK: Files

    private var shelves: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                examLine
                if settings.putAway != nil { PutAwayRow(store: store, subject: subject) }
                NewVersionRows(versions: files.versions(among: contents.documents, apart: settings.apart ?? [])) { version = $0 }
                if contents == SubjectContents() {
                    empty
                } else {
                    documentShelves
                    notebookShelf
                    marksRow
                }
                LectureRows(
                    store: store, subject: subject, documents: contents.documents, hasPlan: outlook != nil,
                    onSet: { asksForLectures = true }, onArrived: { arrived = $0 }
                )
                oldVersions
            }
            .padding(.horizontal, AmgiSpacing.xl)
            .padding(.bottom, AmgiSpacing.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.background)
    }

    /// Only when something was marked.
    @ViewBuilder
    private var marksRow: some View {
        let count = marks.reduce(0) { $0 + $1.marks.count }
        if count > 0 {
            RowGroup {
                Button { showsMarks = true } label: {
                    HStack(spacing: AmgiSpacing.md) {
                        Image(systemName: "highlighter").foregroundStyle(palette.accent).accessibilityHidden(true)
                        Text("Highlights and Side Pages", bundle: .module).foregroundStyle(palette.textPrimary)
                        Spacer(minLength: 0)
                        Text(count, format: .number).foregroundStyle(palette.textSecondary)
                    }
                    .amgiFont(.body)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subjects.marks")
            }
        }
    }

    @ViewBuilder
    private var examLine: some View {
        if let exam = settings.examDate, let short = ExamText.short(exam) {
            Button { store.datingExam = subject } label: {
                HStack(spacing: AmgiSpacing.sm) {
                    FolderMark(tint: settings.tint)
                    Text(short).amgiFont(.bodyEmphasis).foregroundStyle(palette.textPrimary)
                    Text(exam, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("subjects.exam")
        }
    }

    /// Whether the cards are done before the exam, or how far the goal is.
    private var timing: TimingNote? {
        if let goal { return TimingNote(text: OutlookText.text(goal), isLate: goal.isLate) }
        return outlook.map { TimingNote(text: OutlookText.text($0, lectures: settings.lectures?.left ?? 0), isLate: $0.isLate) }
    }

    private func loadOutlook() async {
        guard let deck else {
            outlook = nil
            goal = nil
            return
        }
        goal = (try? await forecasts.goal(of: deck.asDeckInfo, free: store.plan.days.freeOffsets())).flatMap(\.self)
        let found = try? await forecasts.outlook(
            of: deck.asDeckInfo, free: store.plan.days.freeOffsets(), lectures: settings.lectures
        )
        if !Task.isCancelled { outlook = found }
    }

    // MARK: Cards

    @ViewBuilder
    private var noCards: some View {
        if hasLoadedDeck {
            ContentUnavailableView {
                Label(L("No Cards Yet"), systemImage: "rectangle.stack")
            } description: {
                Text("Open a slide and draw a loop to make a card, or take a deck you already have.", bundle: .module)
            } actions: {
                Button(L("Start a New Deck")) { Task { await createDeck() } }
                    .buttonStyle(.amgiProminent)
                Button(L("Choose Deck…")) { picksDeck = true }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func loadDeck() async {
        do {
            deck = HomeNumbers.deck(of: settings, in: try await collection.tree())
            hasLoadedDeck = true
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            hasLoadedDeck = true
        }
    }

    private func study(_ notes: [Int64]) {
        Task {
            do { actions.study(try await ExamRound().start(notes)) } catch { self.error = error.localizedDescription }
        }
    }

    private func connect(_ id: DeckID, name: String) {
        store.change(subject) {
            $0.deckID = id.rawValue
            $0.deckName = name
        }
    }

    /// "::" would make a deck inside another one.
    private func createDeck() async {
        let name = subject.name.replacingOccurrences(of: "::", with: "-")
        do {
            let created = try await deckClient.create(name)
            connect(created.id, name: name)
            collection.apply(created.changes)
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Documents

    /// Rows instead of sheets: on an iPhone, in a narrow window, and with very
    /// large letters.
    private var isNarrow: Bool { sizeClass == .compact || typeSize.isAccessibilitySize }

    /// The same drawings as on Home.
    private var empty: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ShelfTitle(title: L("Put Something Into This Folder"))
            things(all: true)
            Text("Amgi works on its own copy. What you write is kept beside the PDF and never changes it.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
    }

    private func things(all: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 120), spacing: AmgiSpacing.md, alignment: .top)], alignment: .leading, spacing: AmgiSpacing.lg) {
            if all {
                Button(action: chooseFiles) { StartTile(title: L("Add Lecture"), picture: .lecture) }
            }
            ForEach(NotebookKind.offered) { kind in
                Button { newNotebook = kind } label: { StartTile(title: kind.newTitle, picture: kind.picture) }
            }
        }
        .buttonStyle(.pressScale)
    }

    private var documentShelves: some View {
        ForEach(contents.folders, id: \.self) { folder in
            shelf(folder.isEmpty ? L("PDFs") : folder.replacingOccurrences(of: "/", with: " › "), contents.documents.filter { $0.folder == folder })
        }
    }

    private func shelf(_ title: String, _ files: [SubjectFile]) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ShelfTitle(title: title)
            tiles(files)
        }
    }

    @ViewBuilder
    private func tiles(_ files: [SubjectFile]) -> some View {
        if isNarrow {
            LazyVStack(spacing: 0) {
                ForEach(files) { file in
                    tile(file)
                    if file.id != files.last?.id { Divider() }
                }
            }
            .padding(.horizontal, AmgiSpacing.md)
            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
        } else {
            TileShelf(files: files) { file, height, onHeight in tile(file, height: height, onHeight: onHeight) }
        }
    }

    private func tile(
        _ file: SubjectFile, height: CGFloat = TileSize.height, onHeight: @escaping (CGFloat) -> Void = { _ in }
    ) -> some View {
        let writing = files.writing(on: file, of: subject)
        let index = writing.loadIndex()
        return FileTile(
            file: file, folder: writing, page: index.lastPage, detail: detail(of: file, index), cover: file.kind == .pages ? index.notebook?.cover ?? .blue : nil,
            isRow: isNarrow, height: height, onHeight: onHeight, onStudy: file.isLecture ? { studied = file } : nil, onOpen: { show(file) }
        ) {
            items(of: file)
        }
    }

    private func detail(of file: SubjectFile, _ index: WritingIndex) -> String? {
        switch file.kind {
        case .pages: list([index.notebook.map { L("\($0.pages.count) pages") }, videoCount(of: file)])
        case .board: L("Board")
        case .map: mapDetail(index.map)
        case nil: list([videoCount(of: file), index.derivations.isEmpty ? nil : L("\(index.derivations.count) side pages")])
        }
    }

    private func videoCount(of file: SubjectFile) -> String? { videos[file.id].map { L("\($0.count) videos") } }

    private func list(_ parts: [String?]) -> String? {
        let parts = parts.compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var oldVersions: some View {
        if !contents.oldVersions.isEmpty {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                Button { withAnimation(AmgiMotion.standard) { showsOldVersions.toggle() } } label: {
                    HStack(spacing: AmgiSpacing.sm) {
                        Text("Old Versions", bundle: .module).amgiFont(.serifHeading).foregroundStyle(palette.textPrimary)
                        Image(systemName: "chevron.forward")
                            .foregroundStyle(palette.textSecondary)
                            .rotationEffect(.degrees(showsOldVersions ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("subjects.oldVersions")
                if showsOldVersions { tiles(contents.oldVersions) }
            }
        }
    }

    // MARK: Notebooks

    private var notebookShelf: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ShelfTitle(title: L("Notebooks and Maps"))
            if contents.notebooks.isEmpty { things(all: false) } else { tiles(contents.notebooks) }
        }
    }

    @ViewBuilder
    private func items(of file: SubjectFile) -> some View {
        if file.isLecture {
            Button(L("Study This Lecture…"), systemImage: "play.circle") { studied = file }
                .accessibilityIdentifier("subjects.studyLecture")
        }
        if file.kind != .board, file.kind != .map, file.folder != SubjectFiles.oldVersionsFolder { videoItems(of: file) }
        if !file.isNotebook {
            Button(L("Solve on Clean Pages…"), systemImage: "doc.badge.plus") { solved = file }
                .accessibilityIdentifier("subjects.solve")
        }
        if !file.isNotebook, file.folder != SubjectFiles.oldVersionsFolder {
            Button(L("Add a New Version…"), systemImage: "arrow.triangle.2.circlepath") {
                chooseFiles()
                replaced = file
            }
            .accessibilityIdentifier("subjects.newVersion")
        }
        Button(L("Add to the Plan…"), systemImage: "calendar.badge.plus") { planned = .file(file, subject) }
            .accessibilityIdentifier("subjects.plan")
        Button(L("Rename…"), systemImage: "pencil") {
            newName = file.name
            renamed = file
        }
        if store.subjects.count > 1 {
            Menu(L("Move To"), systemImage: "folder") {
                MoveItems(store: store, file: file, from: subject) { error = $0 }
            }
        }
        if file.isNotebook {
            Button(L("Make a Copy"), systemImage: "plus.square.on.square") { perform { _ = try files.copy(file, of: subject) } }
                .accessibilityIdentifier("subjects.copy")
        }
        Button(L("Delete"), systemImage: "trash", role: .destructive) { store.delete(file, of: subject) }
    }

    /// One tap to each part of the lecture.
    @ViewBuilder
    private func videoItems(of file: SubjectFile) -> some View {
        if let own = videos[file.id] {
            Menu(L("Watch the Lecture"), systemImage: "play.rectangle") {
                ForEach(own) { video in
                    Button(video.title, systemImage: video.isLink ? "link" : "play.rectangle") { show(file, video: VideoStart(name: video.name)) }
                }
                Divider()
                Button(L("Add a Video…"), systemImage: "plus") { show(file, video: VideoStart(isAdding: true)) }
                    .accessibilityIdentifier("subjects.addVideo")
            }
            .accessibilityIdentifier("subjects.watch")
        } else {
            Button(L("Add a Video…"), systemImage: "play.rectangle") { show(file, video: VideoStart(isAdding: true)) }
                .accessibilityIdentifier("subjects.addVideo")
        }
    }

    // MARK: Actions

    /// Home and the menu can ask for something new in this folder.
    private func grantWish() async {
        guard let wish = store.wish, wish.folder == subject.id else { return }
        part = .files
        // The page has to be there before something can cover it.
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        store.wish = nil
        switch wish.kind {
        case .documents: chooseFiles()
        case .notebook(let kind): newNotebook = kind
        case .added(let added):
            load()
            versions += added.versions
            if versions.isEmpty { added.only.map { show($0) } } else { askForVersion() }
        }
    }

    private func load() {
        store.load()
        contents = files.contents(of: subject)
        let documents = contents.documents, all = documents + contents.notebooks
        Task { marks = await files.allMarks(in: documents, of: subject) }
        Task { videos = await files.videos(of: all, in: subject) }
    }

    /// Runs a change on disk, then shows what is there now.
    private func perform(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            self.error = error.localizedDescription
        }
        load()
    }

    private func show(_ file: SubjectFile, video: VideoStart? = nil) {
        perform {
            let model = try store.open(file, of: subject)
            model.startsVideo = video
            opened = model
        }
    }

    private func study(_ file: SubjectFile) -> some View {
        LectureStudySheet(file: file, subject: subject, files: files, actions: .init(
            read: { afterSheet = { show(file) } }, watch: { video in afterSheet = { show(file, video: VideoStart(name: video.name)) } },
            study: { deck in afterSheet = { actions.study(deck) } }, test: { wish in afterSheet = { test(wish) } },
            solve: { sheet in afterSheet = { solved = sheet } }, begin: { exercise in afterSheet = { begin(exercise) } }
        ))
    }

    private func begin(_ exercise: Exercise) {
        do { exam = ExamRun(try files.begin(exercise, in: subject), in: subject) } catch { self.error = error.localizedDescription }
    }

    private func test(_ test: SelfTest) {
        perform {
            let model = try store.open(test.file, of: subject)
            model.start(test)
            opened = model
        }
    }

    private func chooseFiles() {
        isAddingMap = false
        replaced = nil
        isAdding = true
    }

    private func addMap(_ result: Result<[URL], any Error>) {
        perform {
            guard let url = try result.get().first else { return }
            opened = try store.open(try files.addMap(from: url, to: subject), of: subject)
        }
    }

    private func openFolderMap() {
        perform {
            let maps = SubjectMaps(files: files, subject: subject)
            opened = try store.open(try maps.ofFolder() ?? maps.createOfFolder(), of: subject)
        }
    }

    private func mapDetail(_ map: MindMap?) -> String {
        guard let map else { return L("Map") }
        return map.isOfFolder ? L("Map of the whole folder") : map.about.map { L("Map of “\($0.name)”") } ?? L("Map")
    }

    private func add(_ result: Result<[URL], any Error>) {
        perform {
            var failure: (any Error)?, isNew = false
            for url in try result.get() {
                do {
                    if let replaced {
                        versions.append(try files.addVersion(url, of: replaced, in: subject))
                        isNew = true
                    } else {
                        let added = try files.addAll([url], to: subject)
                        versions += added.versions
                        isNew = isNew || !added.files.isEmpty
                    }
                } catch {
                    failure = error
                }
            }
            if let failure { throw failure }
            // Otherwise it would look as if nothing had happened.
            if !isNew { store.note = .init(text: L("Nothing new. It is here already.")) }
        }
        askForVersion()
    }

    private func askForVersion() {
        version = versions.isEmpty ? nil : versions.removeFirst()
    }

    private func rename(_ file: SubjectFile) {
        perform {
            try store.rename(file, to: newName, of: subject)
        }
    }
}
