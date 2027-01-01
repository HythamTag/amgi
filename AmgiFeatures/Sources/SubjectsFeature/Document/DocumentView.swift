//
//  DocumentView.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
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
    @State private var studies = false
    @State private var pageSource: PageSource?
    /// The next picture comes on a page and does not become one.
    @State private var isForPicture = false
    /// The box of a map that it is for.
    @State private var boxForPicture: UUID?
    @AppStorage(LiveType.key) private var defaultLiveType = false
    @AppStorage(WordLinks.key) private var linksWords = true
    @AppStorage(MapPenModel.Keys.draws) private var drawsBoxes = true
    @AppStorage(MapPenModel.Keys.types) private var turnsBoxesIntoType = true
    @State private var isExporting = false
    /// How it was written on before.
    @State private var older: OlderWriting?
    @State private var problem: ProblemReport?
    /// The recording of the lecture, beside the pages.
    @State private var video: LectureVideoModel?
    /// Its lecture has videos. The button for them is in the bar then.
    @State private var hasVideo = false
    /// Of the pages and what is beside them together.
    @State private var space = CGSize.zero
    @AppStorage(FileShare.key) private var share = FileShare.half
    @AppStorage(FileSide.wideKey) private var wideSide = FileSide.right
    @AppStorage(FileSide.tallKey) private var tallSide = FileSide.bottom
    @AppStorage(VideoLook.share) private var videoShare = VideoLook.half
    @AppStorage(VideoLook.list) private var hasVideoList = false
    @AppStorage(VideoLook.captions) private var showsVideoCaptions = false
    @ScaledMetric(relativeTo: .footnote) private var videoCaptionHeight: CGFloat = 48
    @AppStorage(VideoDock.key) private var videoDock = VideoDock.window
    @AppStorage(AskWindow.dockKey) private var askDock = VideoDock.window
    @AppStorage(AskWindow.shareKey) private var askShare = VideoLook.half
    @State private var hidesVideo = false
    @State private var isDistractionFree = false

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
    var body: some View {
        withMessages(withSheets(screen))
            .overlay(alignment: .topTrailing) {
                if isDistractionFree {
                    Button(L("Exit Full Screen"), systemImage: "arrow.down.right.and.arrow.up.left") {
                        isDistractionFree = false
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderedProminent)
                    .padding(AmgiSpacing.md)
                    .accessibilityIdentifier("document.exitFullScreen")
                }
            }
            .statusBarHidden(isDistractionFree)
            .pageColour(of: model)
            .onChange(of: model.pageScheme) { ThemeManager.shared.pageScheme = model.pageScheme }
            .onAppear { ThemeManager.shared.pageScheme = model.pageScheme }
    }

    private var screen: some View {
        NavigationStack {
            pages
                .background(palette.background)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(isDistractionFree ? .hidden : .visible, for: .navigationBar)
                .toolbar { toolbar }
        }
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
            LastSteps.note("opened \(model.file.name), \(model.pageCount) pages")
            if model.startsVideo != nil, video == nil { video = LectureVideoModel(document: model) }
            if sizeClass != .compact { model.bringSecondBack() }
            if canShowVideo { hasVideo = await model.findVideos() }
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
                let room = pageRoom(in: space)
                files(in: room.rest(of: space.size)).padding(room)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .ignoresSafeArea(edges: .bottom)
            .accessibilityHidden(styled != nil && model.second == nil)
            // Outside, because its lines have to stay above the keyboard.
            .overlay {
                GeometryReader { proxy in
                    if let map = styled {
                        let room = pageRoom(in: proxy)
                        MapStyleView(model: model, map: map, onStudy: onStudy.map { start in { model.study(map.cards(in: $0), start) } })
                            .padding(secondRoom(in: room.rest(of: proxy.size)))
                            .padding(room)
                    }
                }
            }
            // Outside too: the keyboard pushes it up when someone searches.
            .overlay { videoWindow }
            .askWindow(in: askRoom, column: studyColumn, for: [model, model.second].compactMap(\.self), tools: model.tools)
            // Below the pages, not on the buttons of the video.
            .overlay(alignment: .bottom) { pens.padding(videoRoom(in: space)) }
            .overlay { if paperPage != nil || mapPanel != nil || cardsPage != nil { PanelShade(onTouch: closePanels) } }
            .animation(AmgiMotion.standard, value: model.showsPens)
        }
    }

    /// The small windows of the bar at the top.
    private func closePanels() {
        paperPage = nil
        mapPanel = nil
        cardsPage = nil
    }

    private func files(in size: CGSize) -> some View {
        FileSplit(
            size: size, hasSecond: model.second != nil, name: L("Room for the Two Files"), handleID: "second.handle", share: $share,
            side: secondSide(in: size), onSide: { put(second: $0, in: size) }
        ) {
            let hasDockedAsk = askDock != .window && (model.asked != nil || model.second?.asked != nil)
            paper(isRoomy: size.width > size.height && videoRoom(in: space) == EdgeInsets() && !hasDockedAsk && model.second == nil)
        } second: { place in
            if let second = model.second { panel(of: second, at: place) }
        }
    }

    private func secondSide(in size: CGSize) -> FileSide { size.width > size.height ? wideSide : tallSide }

    private func put(second side: FileSide, in size: CGSize) {
        if size.width > size.height { wideSide = side } else { tallSide = side }
    }

    /// What the second file takes away from the first.
    private func secondRoom(in size: CGSize) -> EdgeInsets {
        model.second == nil ? EdgeInsets() : secondSide(in: size).room(of: share, in: size)
    }

    private func panel(of second: DocumentModel, at place: FilePlace) -> some View {
        SecondFilePanel(model: second, place: place, message: message, onStudy: onStudy, onOpen: { new in
            // The first file and those that wait below it stay where they are.
            if model.waiting.contains(where: { $0 === new }) {
                if new !== model { onOpen(new) }
            } else {
                model.show(second: new)
            }
        }, onChoose: { choosesSecond = true }, onClose: { model.closeSecond() })
            .id(ObjectIdentifier(second))
    }

    /// On an iPhone there is no room for three things.
    private var showsVideo: Bool { video != nil && (sizeClass != .compact || model.openDerivation == nil) }

    /// And none for a small window.
    private func fixedDock(in size: CGSize) -> VideoDock? { sizeClass == .compact ? size.width > size.height ? .right : .bottom : nil }

    private var captionHeight: CGFloat {
        showsVideoCaptions && video?.captions.hasCues == true && video?.problem == nil ? videoCaptionHeight : 0
    }

    /// What the video takes away from the pages.
    private func videoRoom(in size: CGSize) -> EdgeInsets {
        guard showsVideo, !hidesVideo else { return EdgeInsets() }
        return (fixedDock(in: size) ?? videoDock).room(
            of: videoShare, in: size, isBare: !hasVideoList && video?.video != nil, captionHeight: captionHeight
        )
    }

    private func pageRoom(in space: GeometryProxy) -> EdgeInsets {
        videoRoom(in: space.size).adding(askDockRoom(in: space))
    }

    private func askDockRoom(in proxy: GeometryProxy) -> EdgeInsets {
        guard sizeClass != .compact, (model.asked != nil || model.second?.asked != nil), askDock != .window else { return EdgeInsets() }
        guard studyColumn(in: proxy) == nil else { return EdgeInsets() }
        let room = askRoom(in: proxy).size
        let share = AskPlace.dockShare(askShare, on: askDock, in: room)
        return askDock.room(of: share, in: room, isBare: false)
    }

    @ViewBuilder
    private var videoWindow: some View {
        if let video, showsVideo {
            GeometryReader { space in
                let below = space.safeAreaInsets.bottom
                VideoWindow(
                    video: video, room: freeRoom(in: space), whole: self.space, origin: space.frame(in: .global).origin,
                    // The bar of the iPad is there too, and no keyboard.
                    keys: below > 100 ? below : 0, fixed: fixedDock(in: self.space),
                    columnHeight: studyColumn(in: space).map { AskPlace.videoHeight(in: $0.size, share: askShare) },
                    captionHeight: captionHeight, showsCaptions: $showsVideoCaptions, isHidden: $hidesVideo,
                    onCard: { makeCard(from: $0) }, onClose: closeVideo
                )
            }
            .transition(.opacity)
        }
    }

    /// The pens lie at the lower edge of the screen, and a window ends above
    /// them.
    private func studyColumn(in proxy: GeometryProxy) -> CGRect? {
        guard sizeClass != .compact, showsVideo, !hidesVideo, model.asked != nil || model.second?.asked != nil else { return nil }
        return AskPlace.column(in: freeRoom(in: proxy), video: videoDock, videoShare: videoShare, ask: askDock)
    }

    private func askRoom(in proxy: GeometryProxy) -> CGRect {
        let video = videoRoom(in: proxy.size), free = freeRoom(in: proxy)
        let height = min(video.rest(of: proxy.size).height, free.height - video.top)
        return CGRect(x: video.leading, y: video.top, width: max(video.rest(of: free).width, 0), height: max(height, 0))
    }

    private func freeRoom(in space: GeometryProxy) -> CGSize {
        let pens = model.showsPens
            ? max(model.tools.room - space.safeAreaInsets.bottom, 0)
            : 0
        return CGSize(width: space.size.width, height: max(space.size.height - pens, 0))
    }

    /// Not while someone types: the keyboard needs the room.
    @ViewBuilder
    private var pens: some View {
        if model.showsPens {
            if model.mode == .write {
                let front = model.front
                PenBar(
                    tools: model.tools, asks: $model.isAsking, types: front.map == nil ? liveType(for: front) : $turnsBoxesIntoType, onUndo: front.undo, onRedo: front.redo
                ) { newItems(front) } more: { writingItems(front) }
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
                Button(action: close) { BarLabel(title, systemImage: "chevron.backward") }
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
                // On a map someone who tests themselves needs no answers.
                if model.map == nil || model.mode == .read {
                    Button(L("AI Pen"), systemImage: "lasso.and.sparkles") { model.isAsking.toggle() }
                        .accessibilityIdentifier("subjects.loop")
                }
            } else if model.front.typing != nil {
                Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.front.undo() }
                Button(L("Redo"), systemImage: "arrow.uturn.forward") { model.front.redo() }
            }
            if model.canBeStudied, sizeClass != .compact { studyButton }
            // A lecture with videos has them one tap away.
            if canShowVideo, sizeClass != .compact, video != nil || hasVideo { videoButton }
            if hasPages, sizeClass != .compact {
                Menu { pageMenu } label: { BarLabel(L("Page"), systemImage: "doc") }
                    .accessibilityIdentifier("document.page")
                    .popover(item: $paperPage) { paperPanel($0).letsGoAtOnce() }
            }
            if let cards = model.cards, sizeClass != .compact {
                Button { showCards() } label: { cardsLabel(cards) }
                    .accessibilityIdentifier("subjects.cards")
                    .popover(item: $cardsPage) { pageCards(cards, page: $0.id).letsGoAtOnce() }
            }
            menu
                .popover(item: hasPages && sizeClass != .compact ? .constant(nil) : $paperPage) { paperPanel($0).letsGoAtOnce() }
                .popover(item: $mapPanel) { panel in
                    if let map = model.map {
                        switch panel {
                        case .shape: MapShapePanel(map: map).letsGoAtOnce()
                        case .look: MapLookPanel(map: map).letsGoAtOnce()
                        }
                    }
                }
        }
    }

    private var subtitle: String {
        if let map = model.map?.map { return map.isOfFolder ? L("Map of the whole folder") : map.about.map { L("Map of “\($0.name)”") } ?? L("Map") }
        if model.isLocked { return L("Has a password") }
        return model.isBoard ? L("Board") : model.pageTitle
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
        Button(video != nil ? L("Close Video") : hasVideo ? L("Lecture Video") : L("Add a Video…"), systemImage: video == nil ? "play.rectangle" : "play.slash") {
            guard video == nil else { return closeVideo() }
            video = LectureVideoModel(document: model)
        }
        .accessibilityIdentifier("subjects.video")
    }

    private func watch(_ new: LectureVideo) {
        if let video {
            Task { await video.open(new) }
            return
        }
        model.startsVideo = VideoStart(name: new.name)
        video = LectureVideoModel(document: model)
    }

    private func closeVideo() {
        video?.close()
        if let video { hasVideo = !video.found.videos.isEmpty }
        video = nil
        hidesVideo = false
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

    private var hasPages: Bool { !model.isBoard }

    /// Of two files the one that was touched last.
    private var active: DocumentModel { model.mode == .write ? model.front : model }

    /// All about the page on the screen, and nowhere else.
    @ViewBuilder
    private var pageMenu: some View {
        let active = active
        if !active.isBoard {
            PageMenu(
                model: active, onPaper: { paperPage = PaperPage(id: active.currentPage) }, onSource: { choose($0, isForPicture: false) },
                onHide: { hidePage(of: active) }, onNeeded: { message.say(L("Page \(active.index.name(of: $0)) needs this space")) }
            ) {
                let gone = active.deletePages([active.currentPage])
                message.say(L("\(gone.count) pages deleted")) { active.restorePages(gone) }
            }
        }
    }

    private func paperPanel(_ page: PaperPage) -> some View {
        PaperPanel(model: active, page: page.id) { message.error = $0.localizedDescription }
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }

    private var modePicker: some View {
        Picker(L("Mode"), selection: Binding(get: { model.mode }, set: { model.setMode($0) })) {
            Text("Read", bundle: .module).tag(DocumentMode.read)
            Text("Write", bundle: .module).tag(DocumentMode.write)
            Text("Test", bundle: .module).tag(DocumentMode.test)
        }
        .accessibilityIdentifier("subjects.mode")
    }

    private func hidePage(of model: DocumentModel) {
        let page = model.currentPage
        model.setHidden([page], true)
        message.say(L("Page \(model.index.name(of: page)) is hidden")) { model.setHidden([page], false) }
    }

    private var menu: some View {
        Menu {
            Button(
                isDistractionFree ? L("Exit Full Screen") : L("Full Screen"),
                systemImage: isDistractionFree ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
            ) {
                closePanels()
                isDistractionFree.toggle()
            }
            .accessibilityIdentifier("document.fullScreen")
            if !model.isLocked, model.pageCount > 0 { PageColourMenu(model: model) }
            if sizeClass == .compact {
                modePicker
                if hasPages {
                    Menu(L("Page"), systemImage: "doc") { pageMenu }
                        .accessibilityIdentifier("document.page")
                }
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
                    Button(L("Pages, Highlights and Search"), systemImage: "square.grid.2x2") { show(.pages) }
                        .keyboardShortcut("f", modifiers: .command)
                        .accessibilityIdentifier("subjects.pages")
                }
                if let map = model.map, model.mode != .test { boxItems(map) }
                if model.canHaveSecond, sizeClass != .compact { secondButton }
            }
            if let map = model.map { cardItems(map) }
            Section { helpers }
            Section {
                Menu(L("How It Looks"), systemImage: "paintpalette") { lookItems }
                    .accessibilityIdentifier("document.look")
                saveItems
                Button(L("Something's Wrong…"), systemImage: "exclamationmark.bubble", action: report)
                    .accessibilityIdentifier("document.problem")
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("subjects.document.menu")
    }

    /// The menu has to be gone first, or it would be on the picture.
    private func report() {
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            problem = ProblemReport()
        }
    }

    /// Its slides beside a worksheet, or a notebook beside its lecture.
    private var secondButton: some View {
        Button(model.second == nil ? L("Open a Second File…") : L("Close the Second File"), systemImage: "rectangle.split.2x1") {
            if model.second == nil { choosesSecond = true } else { model.closeSecond() }
        }
        .accessibilityIdentifier("subjects.second")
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
                Button(L("New Cards…"), systemImage: "rectangle.stack.badge.plus") { map.cardsWish = .init() }
                    .accessibilityIdentifier("map.cards")
            }
            if let about = map.map.about {
                Button(L("Go to “\(about.name)”"), systemImage: "doc.richtext") { actions.grant(.source(about)) }
                    .accessibilityIdentifier("map.lecture")
            }
        }
    }

    private var studyButton: some View {
        Button(L("Study This Lecture…"), systemImage: "play.circle") {
            finish()
            studies = true
        }
        .accessibilityIdentifier("subjects.studyLecture")
    }

    /// Always here, whether someone reads, writes or tests themselves.
    @ViewBuilder
    private var helpers: some View {
        // With room for it, it is in the bar.
        if model.canBeStudied, sizeClass == .compact { studyButton }
        // A lecture that has videos has its button in the bar.
        if canShowVideo, sizeClass == .compact || !(video != nil || hasVideo) { videoButton }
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
        // Of a page it is in the menu of the page.
        if model.isBoard {
            Button(L("Paper…"), systemImage: "squareshape.split.3x3") { paperPage = PaperPage(id: model.currentPage) }
                .accessibilityIdentifier("notebook.paper")
        }
        if model.document != nil {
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
            Button(L("Older Writing…"), systemImage: "clock.arrow.circlepath", action: lookBack)
                .accessibilityIdentifier("subjects.older")
        }
    }

    private func liveType(for document: DocumentModel) -> Binding<Bool> {
        Binding {
            document.index.turnsWritingIntoType ?? defaultLiveType
        } set: { enabled in
            document.changeIndex { $0.turnsWritingIntoType = enabled }
        }
    }

    /// Only how the pens write. Everything else is behind the three dots.
    @ViewBuilder
    private func writingItems(_ model: DocumentModel) -> some View {
        if model.map != nil {
            Section {
                Toggle(isOn: $drawsBoxes) { Label(L("Draw Boxes and Lines"), systemImage: "rectangle.connected.to.line.below") }
                    .accessibilityIdentifier("map.pen.draws")
            }
        } else {
            Section {
                Toggle(isOn: Binding(
                    get: { model.index.showsWritingGuides == true },
                    set: { shows in model.changeIndex { $0.showsWritingGuides = shows } }
                )) {
                    Label(L("Smart Guideline"), systemImage: "line.3.horizontal")
                }
                .accessibilityIdentifier("document.writingGuides")
                Toggle(isOn: Binding(
                    get: { model.index.alignsLetters == true },
                    set: { aligns in model.changeIndex { $0.alignsLetters = aligns } }
                )) {
                    Label(L("Align Letters"), systemImage: "text.alignleft")
                }
                .accessibilityIdentifier("document.alignLetters")
                Toggle(isOn: Binding(
                    get: { model.index.fixesLetterShapes == true },
                    set: { fixes in model.changeIndex { $0.fixesLetterShapes = fixes } }
                )) {
                    Label(L("Fix Letter Shapes"), systemImage: "scribble.variable")
                }
                .accessibilityLabel(L("Fix Letter Shapes"))
                .accessibilityHint(L("Gently smooths rough strokes while preserving your handwriting."))
                .accessibilityIdentifier("document.fixLetterShapes")
            }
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
            message.say(name.map { L("Kept in this folder as “\($0)”") } ?? (model.isNotebook ? L("It is a page of this notebook now") : L("It is page \(model.index.name(of: model.currentPage)) now")))
        }
    }

    /// - Parameter model: of two files the one that was touched last.
    @ViewBuilder
    private func newItems(_ model: DocumentModel) -> some View {
        if let map = model.map, let box = map.target { newItems(in: box, of: map, on: model) }
        Section(newTitle(model)) {
            if let map = model.map {
                Button(L("New Box"), systemImage: "plus.rectangle") { map.addChild() }
                    .accessibilityIdentifier("map.new")
            }
            // With a box these three are for the box.
            let isFree = model.map?.target == nil
            if isFree {
                Button(L("Text"), systemImage: "character.textbox") { model.addText() }
                    .accessibilityIdentifier("subjects.add.text")
            }
            Button(L("Sticky Note"), systemImage: "note.text") { model.addNote() }
                .accessibilityIdentifier("subjects.add.note")
            if isFree {
                Button(L("Formula…"), systemImage: "function") {
                    model.wish = .formula(model.middleSpot, item: nil)
                }
                .accessibilityIdentifier("subjects.add.formula")
                Menu(L("Picture"), systemImage: "photo") { PageSourceButtons(isPicture: true) { choose($0, isForPicture: true) } }
            }
            Button(L("Paste"), systemImage: "doc.on.clipboard") {
                actions.perform { if try !model.paste() { message.say(L("There is nothing to paste")) } }
            }
            .accessibilityIdentifier("subjects.add.paste")
        }
    }

    /// The box that someone chose, or wrote in last.
    private func newItems(in box: MapBox, of map: MapModel, on model: DocumentModel) -> some View {
        Section(L("In “\(box.shownName)”")) {
            Button(L("Text"), systemImage: "character.textbox") { map.addWords(to: box.id) }
                .accessibilityIdentifier("map.add.text")
            Button(L("Formula…"), systemImage: "function") { model.wish = .formulaInBox(box.id) }
                .accessibilityIdentifier("map.add.formula")
            Menu(L("Picture"), systemImage: "photo") { PageSourceButtons(isPicture: true) { choose($0, isForPicture: true, in: box.id) } }
            Button(L("Side Page"), systemImage: "scroll") { map.addSidePage(to: box.id, on: model) }
                .accessibilityIdentifier("map.add.side")
        }
    }

    private func newTitle(_ model: DocumentModel) -> String {
        if model.hasCompany { return L("On “\(model.nameOfMap ?? model.file.shortName)”") }
        return model.map != nil ? L("On This Map") : model.isBoard ? L("On This Board") : L("On This Page")
    }

    private func choose(_ source: PageSource, isForPicture: Bool, in box: UUID? = nil) {
        self.isForPicture = isForPicture
        boxForPicture = box
        pageSource = source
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
            .sheet(item: $problem) { ProblemSheet($0) { message.say(L("Saved on this iPad")) } }
            .solves(model, isShown: $solves)
            .studies(model, isShown: $studies, onWatch: watch, onStudy: onStudy)
            .pageImporter($pageSource, isPicture: isForPicture) { picked in
                // Pages from the bar above are for the first file, and while
                // someone writes everything is for the one in front.
                let model = active
                actions.perform {
                    if let boxForPicture, let map = model.map {
                        for one in picked { try map.addPicture(one.data, name: one.name, to: boxForPicture) }
                    } else if isForPicture {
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
    }

    /// What went wrong, and what was done.
    private func withMessages(_ view: some View) -> some View {
        view
            .subjectError(Binding(get: { model.cards?.error }, set: { model.cards?.error = $0 }))
            // Above the pens, or the bar of a map.
            .says(message, about: [model, model.second].compactMap(\.self), above: max(model.tools.room, model.map == nil ? AmgiSpacing.xxl : 88))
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

    func adding(_ other: EdgeInsets) -> EdgeInsets {
        EdgeInsets(top: top + other.top, leading: leading + other.leading, bottom: bottom + other.bottom, trailing: trailing + other.trailing)
    }
}
