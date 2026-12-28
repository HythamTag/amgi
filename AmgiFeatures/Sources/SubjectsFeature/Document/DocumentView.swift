//
//  DocumentView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// A PDF or a notebook to read and write on, with the derivation of a formula
/// beside it.
struct DocumentView: View {
    /// What a map looks like, from its menu.
    private enum MapPanel: Int, Identifiable {
        case shape, look

        var id: Int { rawValue }
    }

    /// The panel keeps the page it was opened for.
    private struct PaperPage: Identifiable {
        let id: Int
    }

    /// The cards are shown for the page that was on screen then.
    private struct CardsPage: Identifiable {
        let id: Int
    }

    @Bindable var model: DocumentModel
    /// `nil` where a round of cards can't start.
    private let onStudy: ((DeckID) -> Void)?
    private let onClose: () -> Void
    /// Shows another document, for the slide of a piece.
    private let onOpen: (DocumentModel) -> Void

    @State private var actions: DocumentActions
    @State private var message: DocumentMessage
    @State private var contents: DocumentContentsSheet.Tab?
    @State private var showsContents = false
    @State private var paperPage: PaperPage?
    @State private var mapPanel: MapPanel?
    @State private var cardsPage: CardsPage?
    @State private var changesCover = false
    @State private var choosesSecond = false
    @State private var solves = false
    @State private var pageSource: PageSource?
    /// The next picture comes on a page and does not become one.
    @State private var isForPicture = false
    @AppStorage(LiveType.key) private var turnsIntoType = false
    @AppStorage(WordLinks.key) private var linksWords = true
    @AppStorage(MapPenModel.Keys.draws) private var drawsBoxes = true
    @AppStorage(MapPenModel.Keys.types) private var turnsBoxesIntoType = true
    @State private var isExporting = false
    /// How it was written on before.
    @State private var older: OlderWriting?
    /// The recording of the lecture, beside the pages.
    @State private var video: LectureVideoModel?
    /// Of the pages and what is beside them together.
    @State private var space = CGSize.zero
    @AppStorage(FileShare.key) private var share = FileShare.half
    @AppStorage(VideoLook.share) private var videoShare = VideoLook.half
    @AppStorage(VideoLook.beside) private var liesBeside = false

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(
        model: DocumentModel, onStudy: ((DeckID) -> Void)? = nil, onClose: @escaping () -> Void, onOpen: @escaping (DocumentModel) -> Void
    ) {
        self.model = model
        self.onStudy = onStudy
        self.onClose = onClose
        self.onOpen = onOpen
        let message = DocumentMessage()
        _message = State(initialValue: message)
        _actions = State(initialValue: DocumentActions(model, message: message) { new in
            if !model.showsAsSecond(new) { onOpen(new) }
        })
    }

    /// In parts: all of it at once is too much for the compiler.
    var body: some View { withMessages(withSheets(screen)) }

    private var screen: some View {
        NavigationStack {
            pages
                .background(palette.background)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .slideColour(of: model)
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            finish()
            video?.save()
        }
        // In a narrow window there is room for one file.
        .onChange(of: sizeClass) { if sizeClass == .compact { model.closeSecond() } }
        .onDisappear {
            putAway()
            finish()
            closeVideo()
            model.asked = nil
            model.closeSecond(isLeaving: true)
        }
        .task {
            if model.startsVideo != nil, video == nil { video = LectureVideoModel(document: model) }
            if sizeClass != .compact { model.bringSecondBack() }
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var pages: some View {
        if model.isLocked {
            PDFPasswordView(model: model)
        } else if model.pageCount == 0 {
            ContentUnavailableView(L("This PDF can't be opened"), systemImage: "doc.questionmark")
        } else {
            GeometryReader { space in
                FileSplit(size: space.size, hasSecond: videoIsBeside, name: L("Room for the Video"), handleID: "video.handle", share: $videoShare) {
                    files(in: videoRoom(in: space.size).rest(of: space.size))
                } second: {
                    if let video { VideoPanel(model: video, onCard: { makeCard(from: $0) }, onClose: closeVideo).videoArea() }
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .ignoresSafeArea(edges: .bottom)
            .accessibilityHidden(styled != nil && model.second == nil)
            // Outside, because its lines have to stay above the keyboard.
            .overlay {
                if let map = styled {
                    MapStyleView(model: model, map: map, onStudy: onStudy.map { start in { model.study(map.cards(in: $0), start) } })
                        .padding(model.second == nil ? EdgeInsets() : FileShare.room(of: share, in: space))
                }
            }
            // Outside too: the keyboard pushes it up when someone searches.
            .overlay { videoWindow }
            .overlay { askWindow }
            // Below the pages, not on the buttons of the video.
            .overlay(alignment: .bottom) { pens.padding(videoRoom(in: space)) }
            .animation(AmgiMotion.standard, value: model.showsPens)
        }
    }

    private func files(in size: CGSize) -> some View {
        FileSplit(size: size, hasSecond: model.second != nil, name: L("Room for the Two Files"), handleID: "second.handle", share: $share) {
            paper(isRoomy: size.width > size.height && !videoIsBeside && model.second == nil)
        } second: {
            if let second = model.second { panel(of: second) }
        }
    }

    private func panel(of second: DocumentModel) -> some View {
        SecondFilePanel(model: second, message: message, onStudy: onStudy, onOpen: { new in
            // The first file and those that wait below it stay where they are.
            if model.waiting.contains(where: { $0 === new }) {
                if new !== model { onOpen(new) }
            } else {
                model.show(second: new)
            }
        }, onChoose: { choosesSecond = true }, onClose: { model.closeSecond() })
            .id(ObjectIdentifier(second))
    }

    /// On an iPhone there is no room for three things, and none for a window.
    private var videoIsBeside: Bool {
        video != nil && (sizeClass == .compact ? model.openDerivation == nil : liesBeside)
    }

    /// What the video takes away from the pages, on the right or below.
    private func videoRoom(in size: CGSize) -> EdgeInsets {
        videoIsBeside ? FileShare.room(of: videoShare, in: size) : EdgeInsets()
    }

    @ViewBuilder
    private var videoWindow: some View {
        if let video, sizeClass != .compact, !liesBeside {
            GeometryReader { space in
                VideoWindow(video: video, room: freeRoom(in: space), onCard: { makeCard(from: $0) }, onClose: closeVideo)
            }
            .transition(.opacity)
        }
    }

    /// The pens lie at the lower edge of the screen, and a window ends above
    /// them.
    private func freeRoom(in space: GeometryProxy) -> CGSize {
        let pens = model.showsPens ? max(model.tools.room - space.safeAreaInsets.bottom, 0) : 0
        return CGSize(width: space.size.width, height: max(space.size.height - pens, 0))
    }

    /// Of two files, the one with the question.
    private var askedFile: DocumentModel? { model.asked != nil ? model : model.second?.asked != nil ? model.second : nil }

    @ViewBuilder
    private var askWindow: some View {
        if let file = askedFile, let asked = file.asked, sizeClass != .compact {
            GeometryReader { space in
                let corner = space.frame(in: .global).origin
                AskWindow(model: asked, document: file, room: freeRoom(in: space), loop: asked.loop.offsetBy(dx: -corner.x, dy: -corner.y))
            }
            // Another loop opens another one beside it.
            .id(asked.id)
            .transition(.opacity)
        }
    }

    /// Not while someone types: the keyboard needs the room.
    @ViewBuilder
    private var pens: some View {
        if model.showsPens {
            if model.mode == .write {
                let front = model.front
                PenBar(tools: model.tools, asks: asks, onUndo: front.undo, onRedo: front.redo) { newItems(front) } more: { writingItems(front) }
                    .padding(.bottom, AmgiSpacing.sm)
                    .transition(AmgiMotion.slide(from: .bottom))
            } else {
                // On the paper beside a slide that is only read.
                PenBar(tools: model.tools)
                    .padding(.bottom, AmgiSpacing.sm)
                    .transition(AmgiMotion.slide(from: .bottom))
            }
        }
    }

    /// A loop around boxes is not the one that asks. Of two files, the one
    /// that gets the loop is asked about.
    private var asks: Binding<Bool> {
        Binding(get: { model.isLooping && model.map?.picksBoxes != true }, set: { isOn in
            for file in [model, model.second].compactMap(\.self) {
                file.map?.picksBoxes = false
                file.isLooping = isOn
            }
        })
    }

    /// - Parameter isRoomy: beside a video or a second file there is no room
    ///   for a third column.
    private func paper(isRoomy: Bool) -> some View {
        DocumentPane(model: model, actions: actions, isRoomy: isRoomy, onStudy: onStudy) { show(.pages) }
        .overlay {
            if let draft = model.draft, sizeClass != .compact {
                GeometryReader { space in
                    DraftPanel(model: model, draft: draft, screen: space.size) { keep(draft) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                .padding(.bottom, model.tools.room)
            }
        }
        .sheet(isPresented: Binding(get: { model.draft != nil && sizeClass == .compact }, set: { if !$0, model.draft != nil { model.toggleDraft() } })) {
            if let draft = model.draft { DraftCover(model: model, draft: draft) { keep(draft) } }
        }
    }

    /// The map while it is a list or a wall.
    private var styled: MapModel? { model.map.flatMap { $0.style == .map || model.mode == .test ? nil : $0 } }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Before the name, not after it, where the system puts what cancels.
        ToolbarItem(placement: .topBarLeading) {
            if let title = model.closeTitle {
                Button(title, systemImage: "chevron.backward", action: close)
                    .labelStyle(.titleAndIcon)
            } else if let origin = model.origin {
                Button(action: close) {
                    HStack(spacing: AmgiSpacing.xs) {
                        Image(systemName: "chevron.backward")
                        if sizeClass != .compact { Text(origin.file.name).lineLimit(1) }
                    }
                }
                .accessibilityLabel(L("Back to \(origin.file.name)"))
                .accessibilityIdentifier("subjects.back")
            } else {
                Button(L("Close"), systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
            }
        }
        ToolbarItem(placement: sizeClass == .compact ? .principal : .topBarLeading) {
            Button { show(.pages) } label: {
                VStack(alignment: sizeClass == .compact ? .center : .leading, spacing: 0) {
                    Text(model.nameOfMap ?? (sizeClass == .compact ? model.file.name : model.file.shortName))
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .amgiFont(.micro, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
                // The bar would leave only a few letters of it.
                .fixedSize(horizontal: sizeClass != .compact, vertical: false)
                .padding(.trailing, sizeClass == .compact ? 0 : AmgiSpacing.md)
            }
            .buttonStyle(.plain)
            .disabled(model.isLocked)
            .accessibilityHint(model.map != nil ? L("Shows all boxes") : model.isBoard ? L("Shows what is on this board") : L("Shows all pages"))
        }
        if sizeClass != .compact, !model.isLocked {
            ToolbarItem(placement: .principal) {
                modePicker
                    .pickerStyle(.segmented)
                    .fixedSize()
            }
        }
        // Nothing to do before the pages are there.
        if !model.isLocked { tools }
    }

    @ToolbarContentBuilder
    private var tools: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            // Everything to write with is in the bar of the pens.
            if model.mode != .write {
                // On a map it is always with the pens.
                if model.map == nil {
                    Button(L("AI Pen"), systemImage: "lasso.and.sparkles") { asks.wrappedValue.toggle() }
                        .accessibilityIdentifier("subjects.loop")
                }
            } else if model.front.typing != nil {
                Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.front.undo() }
                Button(L("Redo"), systemImage: "arrow.uturn.forward") { model.front.redo() }
            }
            // A lecture that was watched here before is one tap away.
            if canShowVideo, sizeClass != .compact, video != nil || model.hasVideo { videoButton }
            if canAdd, sizeClass != .compact {
                Menu { newPageItems(model) } label: { Label(L("Add"), systemImage: "plus") }
                    .accessibilityIdentifier("notebook.add")
            }
            if let cards = model.cards, sizeClass != .compact {
                Button { showCards() } label: { cardsLabel(cards) }
                    .accessibilityIdentifier("subjects.cards")
                    .popover(item: $cardsPage) { pageCards(cards, page: $0.id) }
            }
            menu
                .popover(item: $paperPage) { page in
                    PaperPanel(model: model, page: page.id) { message.error = $0.localizedDescription }
                        .presentationDetents([.medium, .large])
                        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                }
                .popover(item: $mapPanel) { panel in
                    if let map = model.map {
                        switch panel {
                        case .shape: MapShapePanel(map: map)
                        case .look: MapLookPanel(map: map)
                        }
                    }
                }
        }
    }

    private var subtitle: String {
        if let map = model.map?.map { return map.isOfFolder ? L("Map of the whole folder") : map.about.map { L("Map of “\($0.name)”") } ?? L("Map") }
        if model.isLocked { return L("Has a password") }
        return model.isBoard ? L("Board") : L("Page \(model.currentPage + 1) of \(model.pageCount)")
    }

    private func close() {
        putAway()
        finish()
        closeVideo()
        onClose()
    }

    // MARK: Older versions

    private func lookBack() {
        model.map?.endNaming()
        model.pauseTools(true)
        older = OlderWriting(of: model)
    }

    private func goBack(to version: WritingHistory.Version) {
        actions.perform {
            guard let before = try model.goBack(to: version) else { return }
            message.say(L("Back to how it was: \(OlderWriting.text(version.date))")) {
                actions.perform { _ = try model.goBack(to: before) }
            }
        }
    }

    // MARK: Video

    private var canShowVideo: Bool { model.subjectFolder != nil && !model.isBoard && model.map == nil }

    private var videoButton: some View {
        Button(video == nil ? L("Lecture Video") : L("Close Video"), systemImage: video == nil ? "play.rectangle" : "play.slash") {
            guard video == nil else { return closeVideo() }
            video = LectureVideoModel(document: model)
        }
        .accessibilityIdentifier("subjects.video")
    }

    private func closeVideo() {
        video?.close()
        if video?.video != nil { model.hasVideo = true }
        video = nil
    }

    /// The slide is the question, and what was said about it the answer.
    private func makeCard(from moment: LectureVideoModel.Moment) {
        guard model.layout.slides.indices.contains(moment.page) else { return }
        let slide = CGRect(origin: .zero, size: model.layout.slides[moment.page])
        let maker = CardMakerModel(deckID: model.deckID) { [model] in await model.picture(page: moment.page, rect: slide) }
        maker.answerKind = .typed
        maker.answerText = moment.words
        actions.present(maker, for: moment.page)
    }

    /// Before the document goes away. The timer saves too, but then someone
    /// may still be typing.
    private func putAway() { for file in [model, model.second].compactMap(\.self) { file.putAway() } }

    private func finish() {
        model.draft?.save()
        for file in [model, model.second].compactMap(\.self) {
            file.map?.endNaming()
            file.save()
        }
    }

    private func cardsLabel(_ cards: DocumentCards) -> some View {
        let count = cards.linked(to: model.currentPage, in: model).count
        return HStack(spacing: AmgiSpacing.xs) {
            Image(systemName: "rectangle.stack")
            if count > 0 { Text(count, format: .number).monospacedDigit() }
        }
        .accessibilityElement()
        .accessibilityLabel(model.cardsTitle(page: model.currentPage))
        .accessibilityValue(Text(count, format: .number))
    }

    private func showCards() {
        // The popover must know the document as it is on disk.
        model.save()
        cardsPage = CardsPage(id: model.currentPage)
    }

    private func pageCards(_ cards: DocumentCards, page: Int) -> some View {
        PageCardsView(model: model, cards: cards, page: page, onAdd: {
            actions.present(CardMakerModel(deckID: model.deckID), for: page)
        }, onStudy: onStudy)
    }

    /// While someone writes, this is in the bar of the pens.
    private var canAdd: Bool { model.mode != .write && model.isNotebook && !model.isBoard }

    private var modePicker: some View {
        Picker(L("Mode"), selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
            // On a map the pencil always writes, and a finger always moves.
            if model.map == nil {
                Text("Read", bundle: .module).tag(DocumentMode.read)
                Text("Write", bundle: .module).tag(DocumentMode.write)
            } else {
                Text("Map", bundle: .module).tag(DocumentMode.write)
            }
            Text("Test", bundle: .module).tag(DocumentMode.test)
        }
        .accessibilityIdentifier("subjects.mode")
    }

    private var menu: some View {
        Menu {
            if sizeClass == .compact {
                modePicker
                if canAdd { Menu(L("Add"), systemImage: "plus") { newPageItems(model) } }
                if model.cards != nil {
                    Button(model.cardsTitle(page: model.currentPage), systemImage: "rectangle.stack") {
                        showCards()
                    }
                }
            }
            Section {
                if model.isBoard {
                    Button(L("Find and Go To…"), systemImage: "magnifyingglass") { show(.pages) }
                        .keyboardShortcut("f", modifiers: .command)
                        .accessibilityIdentifier("board.contents")
                } else {
                    pageItems
                }
                if let map = model.map, model.mode != .test { boxItems(map) }
                if model.canHaveSecond, sizeClass != .compact { secondButton }
            }
            if let map = model.map { cardItems(map) }
            Section(L("Study Help")) { helpers }
            Section {
                Menu(L("How It Looks"), systemImage: "paintpalette") { lookItems }
                    .accessibilityIdentifier("document.look")
                saveItems
            }
            if model.isNotebook, !model.isBoard {
                Section {
                    Button(L("Delete This Page"), systemImage: "trash", role: .destructive, action: deletePage)
                }
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("subjects.document.menu")
    }

    /// Its slides beside a worksheet, or a notebook beside its lecture.
    private var secondButton: some View {
        Button(model.second == nil ? L("Open a Second File…") : L("Close the Second File"), systemImage: "rectangle.split.2x1") {
            if model.second == nil { choosesSecond = true } else { model.closeSecond() }
        }
        .accessibilityIdentifier("subjects.second")
    }

    @ViewBuilder
    private var pageItems: some View {
        let isBookmarked = model.index.bookmarks.contains(model.currentPage)
        Button(L("Pages, Highlights and Search"), systemImage: "square.grid.2x2") { show(.pages) }
            .keyboardShortcut("f", modifiers: .command)
            .accessibilityIdentifier("subjects.pages")
        Button(
            isBookmarked ? L("Remove Bookmark") : L("Bookmark This Page"),
            systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
        ) { model.toggleBookmark(model.currentPage) }
        Button(model.isNotebook ? L("Make This Page Longer") : L("Add Space Below Page"), systemImage: "rectangle.bottomhalf.inset.filled") {
            model.addSpace(below: model.currentPage)
        }
        if model.canRemoveSpace(below: model.currentPage) {
            Button(L("Remove Empty Space"), systemImage: "rectangle.compress.vertical") {
                model.removeSpace(below: model.currentPage)
            }
        }
    }

    @ViewBuilder
    private func boxItems(_ map: MapModel) -> some View {
        if model.mode == .write, map.style == .map {
            Button(L("Choose Several Boxes"), systemImage: "checkmark.circle") { model.pickBoxes() }
                .accessibilityIdentifier("map.select")
            Button(L("Tidy Up the Map"), systemImage: "wand.and.stars") { map.setTidy(true) }
                .disabled(map.map.isTidy)
                .accessibilityIdentifier("map.tidy")
        }
    }

    /// The cards of a map, and the lecture that it is about.
    private func cardItems(_ map: MapModel) -> some View {
        Section {
            if let onStudy {
                let cards = map.cards(below: [map.map.middle.id])
                if !cards.isEmpty {
                    Button(L("Study the \(cards.count) Cards of This Map"), systemImage: "play") { model.study(cards, onStudy) }
                        .accessibilityIdentifier("map.studyAll")
                }
            }
            if model.cards != nil {
                Button(L("New Cards From This Map…"), systemImage: "rectangle.stack.badge.plus") { map.cardsWish = .init() }
                    .accessibilityIdentifier("map.cards")
            }
            if let about = map.map.about {
                Button(L("Go to “\(about.name)”"), systemImage: "doc.richtext") { actions.grant(.source(about)) }
                    .accessibilityIdentifier("map.lecture")
            }
        }
    }

    /// Always here, whether someone reads, writes or tests themselves.
    @ViewBuilder
    private var helpers: some View {
        // A lecture that was watched here before has its button in the bar.
        if canShowVideo, sizeClass == .compact || !(video != nil || model.hasVideo) { videoButton }
        if let maps = model.maps, model.map == nil, !model.isNotebook {
            Button(L("Map of This Lecture"), systemImage: NotebookKind.map.symbol) {
                if let file = maps.map(about: model.identity) {
                    actions.grant(.source(maps.source(of: file)))
                } else {
                    actions.makesMap = true
                }
            }
            .accessibilityIdentifier("subjects.lectureMap")
        }
        if model.canBeSolved {
            Button(L("Solve on Clean Pages…"), systemImage: "doc.badge.plus") {
                finish()
                solves = true
            }
            .accessibilityIdentifier("document.solve")
        }
        Toggle(isOn: Binding(get: { model.draft != nil }, set: { _ in model.toggleDraft() })) {
            Label(L("Draft Paper"), systemImage: "note")
        }
        .accessibilityIdentifier("subjects.draft")
        Toggle(isOn: Binding(get: { model.clock != nil }, set: { startClock($0) })) { Label(L("Clock"), systemImage: "stopwatch") }
            .accessibilityIdentifier("subjects.clock")
    }

    @ViewBuilder
    private var lookItems: some View {
        if let map = model.map, model.mode != .test {
            MapStylePicker(map: map)
            Button(L("Shape of the Map…"), systemImage: "list.bullet.indent") {
                map.stopChoosing()
                mapPanel = .shape
            }
            .accessibilityIdentifier("map.shape")
            Button(L("What I See…"), systemImage: "eye") { mapPanel = .look }
                .accessibilityIdentifier("map.look")
        }
        if model.isNotebook {
            Button(L("Paper…"), systemImage: "squareshape.split.3x3") { paperPage = PaperPage(id: model.currentPage) }
                .accessibilityIdentifier("notebook.paper")
        }
        if model.document != nil {
            SlideColourMenu()
            if model.maps != nil {
                Toggle(isOn: $linksWords) { Label(L("Underline Words From My Maps"), systemImage: "link") }
                    .accessibilityIdentifier("subjects.wordLinks")
            }
        }
        if let kind = model.file.kind {
            Button(kind.colourItem, systemImage: kind == .pages ? "book.closed" : "paintpalette") { changesCover = true }
        }
    }

    @ViewBuilder
    private var saveItems: some View {
        if let map = model.map {
            Menu(L("Save or Share"), systemImage: "square.and.arrow.up") {
                Button(L("As a PDF…"), systemImage: "doc.richtext") { Task { await export() } }
                Button(L("As a Picture…"), systemImage: "photo") { Task { await export(asPicture: true) } }
                Button(L("For Another Map App…"), systemImage: "list.bullet.indent") { exportText(of: map) }
                    .accessibilityIdentifier("map.save.text")
            }
            .disabled(isExporting)
        } else {
            Button(model.isNotebook ? L("Save as a PDF…") : L("Share as New PDF…"), systemImage: "square.and.arrow.up") {
                Task { await export() }
            }
            .disabled(isExporting)
        }
        if model.folder.keepsOlder {
            Button(model.map == nil ? L("Older Writing…") : L("Older Versions…"), systemImage: "clock.arrow.circlepath", action: lookBack)
                .accessibilityIdentifier("subjects.older")
        }
    }

    /// Only how the pens write. Everything else is behind the three dots.
    @ViewBuilder
    private func writingItems(_ model: DocumentModel) -> some View {
        Section {
            if model.map == nil {
                Toggle(isOn: $turnsIntoType) { Label(L("Turn Into Type While I Write"), systemImage: "textformat") }
                    .accessibilityIdentifier("subjects.liveType")
            } else {
                Toggle(isOn: $drawsBoxes) { Label(L("Draw Boxes and Lines"), systemImage: "rectangle.connected.to.line.below") }
                    .accessibilityIdentifier("map.pen.draws")
                Toggle(isOn: $turnsBoxesIntoType) { Label(L("Turn Into Type While I Write"), systemImage: "textformat") }
                    .accessibilityIdentifier("map.pen.types")
            }
            Toggle(isOn: Binding(get: { model.large != nil }, set: { _ in model.toggleLarge() })) {
                Label(L("Write in Large"), systemImage: "plus.magnifyingglass")
            }
            .accessibilityIdentifier("subjects.large")
        }
    }

    private func startClock(_ isOn: Bool) {
        var new = ExamClock(limit: nil)
        new.start()
        model.clock = isOn ? new : nil
    }

    private func keep(_ draft: DraftPaper) {
        actions.perform {
            let name = try model.keep(draft)
            draft.replace(with: PKDrawing())
            model.toggleDraft()
            message.say(name.map { L("Kept in this folder as “\($0)”") } ?? L("It is a page of this notebook now"))
        }
    }

    /// - Parameter model: of two files the one that was touched last.
    @ViewBuilder
    private func newItems(_ model: DocumentModel) -> some View {
        Section(newTitle(model)) {
            if let map = model.map {
                Button(L("New Box"), systemImage: "plus.rectangle") { map.addChild() }
                    .accessibilityIdentifier("map.new")
            }
            Button(L("Text"), systemImage: "character.textbox") { model.addText() }
                .accessibilityIdentifier("subjects.add.text")
            Button(L("Sticky Note"), systemImage: "note.text") { model.addNote() }
                .accessibilityIdentifier("subjects.add.note")
            Button(L("Formula…"), systemImage: "function") {
                model.wish = .formula(model.middleSpot, item: nil)
            }
            .accessibilityIdentifier("subjects.add.formula")
            Menu(L("Picture"), systemImage: "photo") { PageSourceButtons(isPicture: true) { choose($0, isForPicture: true) } }
            Button(L("Paste"), systemImage: "doc.on.clipboard") {
                actions.perform { if try !model.paste() { message.say(L("There is nothing to paste")) } }
            }
            .accessibilityIdentifier("subjects.add.paste")
        }
        if model.isNotebook, !model.isBoard { newPageItems(model) }
    }

    private func newTitle(_ model: DocumentModel) -> String {
        if model.hasCompany { return L("On “\(model.nameOfMap ?? model.file.shortName)”") }
        return model.map != nil ? L("On This Map") : model.isBoard ? L("On This Board") : L("On This Page")
    }

    @ViewBuilder
    private func newPageItems(_ model: DocumentModel) -> some View {
        Section {
            Button(L("New Page"), systemImage: "plus") { model.addPage(after: model.currentPage) }
                .accessibilityIdentifier("notebook.newPage")
            Button(L("Copy of This Page"), systemImage: "plus.square.on.square") { model.copyPages([model.currentPage]) }
        }
        Section(L("Page From")) { PageSourceButtons { choose($0, isForPicture: false) } }
    }

    private func choose(_ source: PageSource, isForPicture: Bool) {
        self.isForPicture = isForPicture
        pageSource = source
    }

    private func deletePage() {
        let gone = model.deletePages([model.currentPage])
        message.say(L("\(gone.count) pages deleted")) { model.restorePages(gone) }
    }

    // MARK: Sheets

    /// Contents, older writing, pages and the second file.
    private func withSheets(_ view: some View) -> some View {
        view
            .sheet(isPresented: $showsContents) {
                DocumentContentsSheet(model: model, tab: contents ?? .pages)
            }
            .fullScreenCover(item: $older, onDismiss: { model.pauseTools(false) }) { older in
                OlderWritingView(older: older, onGoBack: goBack)
            }
            .sheet(isPresented: $changesCover) {
                NotebookSheet(kind: model.file.kind ?? .pages, purpose: .cover(name: model.file.name), notebook: model.index.notebook ?? .new()) { _, new in
                    model.changeNotebook {
                        $0.coverName = new.coverName
                        $0.growsByItself = new.growsByItself
                    }
                }
            }
            .sheet(isPresented: $choosesSecond) {
                SecondFilePicker(model: model) { file in
                    closeVideo()
                    actions.perform { try model.openSecond(file) }
                }
            }
            .solves(model, isShown: $solves)
            .pageImporter($pageSource, isPicture: isForPicture) { picked in
                // Pages from the bar above are for the first file, and while
                // someone writes everything is for the one in front.
                let model = model.mode == .write ? model.front : model
                actions.perform {
                    if isForPicture {
                        for one in picked { try model.addPicture(one.data, name: one.name, at: model.middleSpot) }
                    } else {
                        try model.addPages(from: picked, after: model.currentPage)
                    }
                }
            } onError: {
                message.error = $0.localizedDescription
            }
            .sheet(item: sizeClass == .compact ? $cardsPage : .constant(nil)) { page in
                if let cards = model.cards { pageCards(cards, page: page.id) }
            }
            // On an iPhone there is no room beside the loop.
            .sheet(item: sizeClass == .compact ? $model.asked : .constant(nil)) { asked in
                AskPanel(model: asked, document: model) { model.asked = nil }
                    .penBar(model.tools, isShown: !asked.isWorking && !asked.isTyping && asked.side == .written)
                    .presentationDetents([.medium, .large])
                    // A question that was written must not go with a stroke
                    // near the edge.
                    .interactiveDismissDisabled(!asked.isUnused)
            }
    }

    /// What went wrong, and what was done.
    private func withMessages(_ view: some View) -> some View {
        view
            .subjectError($message.error)
            .subjectError(Binding(get: { model.cards?.error }, set: { model.cards?.error = $0 }))
            .overlay(alignment: .bottom) {
                VStack(spacing: AmgiSpacing.sm) {
                    FormulaQuestionBar(questions: model.questions)
                    if let second = model.second { FormulaQuestionBar(questions: second.questions) }
                    FeedbackToast(
                        feedback: message.text, onUndo: message.undo.map { undo in { message.text = nil; undo() } }, onDismiss: { message.text = nil }
                    )
                }
                // Above the pens, or the bar of a map.
                .padding(.bottom, max(model.tools.room, model.map == nil ? AmgiSpacing.xxl : 88))
            }
            .animation(AmgiMotion.momentum, value: message.text)
            .task(id: message.id) {
                guard message.text != nil else { return }
                try? await Task.sleep(for: .seconds(message.undo == nil ? 3 : 6))
                if !Task.isCancelled { message.text = nil }
            }
            .alert(L("Couldn't save your writing"), isPresented: Binding(
                get: { model.saveError != nil }, set: { if !$0 { model.saveError = nil } }
            )) {
                Button(L("Try Again")) { model.save() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text(model.saveError ?? "")
            }
    }

    private func show(_ tab: DocumentContentsSheet.Tab) {
        contents = tab
        showsContents = true
    }

    private func exportText(of map: MapModel) {
        map.endNaming()
        actions.perform {
            let url = URL.temporaryDirectory.appending(path: "\(model.file.name).opml")
            try Data(MapText.opml(map.map).utf8).write(to: url, options: .atomic)
            actions.shared = .init(item: url)
        }
    }

    private func export(asPicture: Bool = false) async {
        isExporting = true
        defer { isExporting = false }
        model.save()
        do {
            let url = try await model.export()
            actions.shared = .init(item: asPicture ? try await PagePicture.file(from: url) : url)
        } catch {
            message.error = error.localizedDescription
        }
    }
}

private extension EdgeInsets {
    func rest(of size: CGSize) -> CGSize { CGSize(width: size.width - leading - trailing, height: size.height - top - bottom) }
}

private extension View {
    func videoArea() -> some View { accessibilityElement(children: .contain).accessibilityIdentifier("video.panel") }
}
