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
    private struct Shared: Identifiable {
        let id = UUID()
        let item: Any
    }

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

    /// The cards are read again after every change of the collection, and
    /// sorted again when the pages of a notebook change.
    private struct CardsKey: Equatable {
        let generation: Int?
        let sheets: [UUID]?
        let round: Int
    }

    /// The words are read again after something went on a map.
    private struct WordsKey: Equatable {
        let isOn: Bool
        let isOnItsWay: Bool
    }

    @Bindable var model: DocumentModel
    /// `nil` where a round of cards can't start.
    var onStudy: ((DeckID) -> Void)?
    let onClose: () -> Void
    /// Shows another document, for the slide of a piece.
    let onOpen: (DocumentModel) -> Void

    @State private var contents: DocumentContentsSheet.Tab?
    @State private var showsContents = false
    @State private var shared: Shared?
    /// The loop in the coordinates of the page view: its menu points there.
    @State private var loopFrame = CGRect.zero
    @State private var wordFrame = CGRect.zero
    @State private var cardMaker: CardMakerModel?
    @State private var message: String?
    @State private var messageID = 0
    /// Takes back what the message is about.
    @State private var undo: (() -> Void)?
    @State private var mapPiece: Piece?
    @State private var summary: SummaryModel?
    @State private var asked: AskModel?
    /// Goes on the map together with the piece.
    @State private var mapSummary: SummaryModel?
    @State private var makesMap = false
    @State private var paperPage: PaperPage?
    @State private var mapPanel: MapPanel?
    @State private var cardsPage: CardsPage?
    @State private var changesCover = false
    @State private var pageSource: PageSource?
    /// The next picture comes on a page and does not become one.
    @State private var isForPicture = false
    @State private var formula: FormulaSheet.Request?
    @State private var typeMaker: TypeMakerModel?
    @AppStorage(LiveType.key) private var turnsIntoType = false
    @AppStorage(WordLinks.key) private var linksWords = true
    @AppStorage(MapPenModel.Keys.draws) private var drawsBoxes = true
    @AppStorage(MapPenModel.Keys.types) private var turnsBoxesIntoType = true
    @State private var error: String?
    @State private var isExporting = false
    /// How it was written on before.
    @State private var older: OlderWriting?
    /// The recording of the lecture, beside the pages.
    @State private var video: LectureVideoModel?
    /// Of the pages and the video together.
    @State private var space = CGSize.zero

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// In parts: all of it at once is too much for the compiler.
    var body: some View { withMessages(withMaps(withMakers(withReading(screen)))) }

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
        .onDisappear {
            finish()
            closeVideo()
        }
        .task {
            if model.startsVideo != nil, video == nil { video = LectureVideoModel(document: model) }
            model.map?.pen.opened()
            guard model.asksForMap else { return }
            model.asksForMap = false
            makesMap = true
        }
        .task(id: CardsKey(generation: model.cards?.generation, sheets: model.index.notebook?.pages.map(\.id), round: model.round)) {
            await model.cards?.load(for: model)
        }
        .task(id: WordsKey(isOn: linksWords, isOnItsWay: mapPiece != nil || makesMap)) { await model.words.load(for: model, isOn: linksWords) }
    }

    /// Contents, sharing, older writing and new cards.
    private func withReading(_ view: some View) -> some View {
        view
            .sheet(isPresented: $showsContents) {
                DocumentContentsSheet(model: model, tab: contents ?? .pages)
            }
            .sheet(item: $shared) { ShareSheet(items: [$0.item]) }
            .fullScreenCover(item: $older, onDismiss: { model.pauseTools(false) }) { older in
                OlderWritingView(older: older, onGoBack: goBack)
            }
            .sheet(item: $cardMaker) { maker in
                CardMakerSheet(model: maker, tools: model.tools) { deck in
                    let name = deck.title
                    show(message: L("Card added to \(name)"))
                }
            }
    }

    /// Pages, pictures, formulas and type.
    private func withMakers(_ view: some View) -> some View {
        view
            .sheet(isPresented: $changesCover) {
                NotebookSheet(kind: model.file.kind ?? .pages, purpose: .cover(name: model.file.name), notebook: model.index.notebook ?? .new()) { _, new in
                    model.changeNotebook {
                        $0.coverName = new.coverName
                        $0.growsByItself = new.growsByItself
                    }
                }
            }
            .pageImporter($pageSource, isPicture: isForPicture) { picked in
                perform {
                    if isForPicture {
                        for one in picked { try model.addPicture(one.data, name: one.name, at: model.middleSpot) }
                    } else {
                        try model.addPages(from: picked, after: model.currentPage)
                    }
                }
            } onError: {
                error = $0.localizedDescription
            }
            .sheet(item: $formula) { FormulaSheet(request: $0) }
            .background {
                if let live = model.liveType { FormulaWebView(page: live.pictures).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true) }
                if let pen = model.map?.pen, model.mode == .write || pen.isAwake {
                    FormulaWebView(page: pen.pictures).opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onChange(of: turnsIntoType, initial: true) { model.setLiveType(turnsIntoType) }
            .sheet(item: $typeMaker) { maker in
                TypeSheet(model: maker, folder: model.folder) { text, keeps in
                    perform { try model.turnIntoType(text, strokes: maker.strokes, colour: maker.colour, on: maker.page, keeps: keeps) }
                }
            }
    }

    /// What goes on a map, and the cards of a page.
    private func withMaps(_ view: some View) -> some View {
        view
            .sheet(item: $summary) { summary in
                SummarySheet(model: summary, document: model) { goOn(with: summary, $0) }
            }
            .sheet(item: $asked) { asked in
                AskSheet(model: asked, document: model) { goOn(with: asked, $0) }
            }
            .sheet(item: $mapPiece) { piece in
                if let maps = model.maps {
                    PutOnMapSheet(model: model, maps: maps, piece: piece, summary: mapSummary?.piece.id == piece.id ? mapSummary : nil) { done in
                        show(message: L("It is on the map “\(done.map.name)”")) {
                            perform { try model.change(done.map, of: maps) { $0.remove([done.box]) } }
                        }
                    }
                }
            }
            .sheet(isPresented: $makesMap) {
                if let maps = model.maps {
                    LectureMapSheet(model: model, maps: maps) { file in grant(.source(maps.source(of: file))) }
                }
            }
            .onChange(of: model.wish) { _, wish in
                guard let wish else { return }
                model.wish = nil
                grant(wish)
            }
            .sheet(item: sizeClass == .compact ? $cardsPage : .constant(nil)) { page in
                if let cards = model.cards { pageCards(cards, page: page.id) }
            }
    }

    /// What went wrong, and what was done.
    private func withMessages(_ view: some View) -> some View {
        view
            .subjectError($error)
            .subjectError(Binding(get: { model.cards?.error }, set: { model.cards?.error = $0 }))
            .overlay(alignment: .bottom) {
                VStack(spacing: AmgiSpacing.sm) {
                    FormulaQuestionBar(questions: model.questions)
                    FeedbackToast(feedback: message, onUndo: undo.map { undo in { message = nil; undo() } }, onDismiss: { message = nil })
                }
                // Above the pens, or the bar of a map.
                .padding(.bottom, max(model.tools.room, model.map == nil ? AmgiSpacing.xxl : 88))
            }
            .animation(AmgiMotion.momentum, value: message)
            .task(id: messageID) {
                guard message != nil else { return }
                try? await Task.sleep(for: .seconds(undo == nil ? 3 : 6))
                if !Task.isCancelled { message = nil }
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

    // MARK: Pages and derivation

    @ViewBuilder
    private var pages: some View {
        if model.isLocked {
            PDFPasswordView(model: model)
        } else if model.pageCount == 0 {
            ContentUnavailableView(L("This PDF can't be opened"), systemImage: "doc.questionmark")
        } else {
            GeometryReader { space in
                VideoSplit(
                    video: video, isHidden: hidesVideo, size: space.size,
                    onCard: { makeCard(from: $0) }, onClose: closeVideo
                ) { paper(isWide: space.size.width > space.size.height) }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .ignoresSafeArea(edges: .bottom)
            .accessibilityHidden(styled != nil)
            // Outside, because its lines have to stay above the keyboard.
            .overlay {
                if let map = styled {
                    MapStyleView(model: model, map: map, onStudy: onStudy.map { start in { model.study(map.cards(in: $0), start) } })
                }
            }
            // Below the pages, not on the buttons of the video.
            .overlay(alignment: .bottom) { pens.padding(video == nil || hidesVideo ? EdgeInsets() : VideoSplit<EmptyView>.room(in: space)) }
            .animation(AmgiMotion.standard, value: model.hasPens)
        }
    }

    private var hidesVideo: Bool { sizeClass == .compact && model.openDerivation != nil }

    /// Not while someone types: the keyboard needs the room.
    @ViewBuilder
    private var pens: some View {
        if model.hasPens {
            if model.mode == .write {
                PenBar(tools: model.tools, asks: asks, onUndo: model.undo, onRedo: model.redo) { newItems } more: { writingItems }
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

    /// A loop around boxes is not the one that asks.
    private var asks: Binding<Bool> {
        Binding(get: { model.isLooping && model.map?.picksBoxes != true }, set: { isOn in
            model.map?.picksBoxes = false
            model.isLooping = isOn
        })
    }

    /// Beside a video there is no room for a third column.
    private func paper(isWide: Bool) -> some View {
        VStack(spacing: 0) {
            pageArea(isWide: isWide)
            if let large = model.large {
                LargeWritingPanel(model: model, large: large)
                    .padding(.bottom, WritingTools.barHeight)
            }
        }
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

    private func pageArea(isWide: Bool) -> some View {
        let layout = isWide && video == nil
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            DocumentPages(model: model, content: DocumentPages.Content(model: model, accent: palette.accent), onPiece: { piece, frame in
                guard let map = model.map, map.picksBoxes else {
                    loopFrame = frame
                    model.take(piece)
                    return
                }
                model.isLooping = false
                map.choose(in: piece.rect)
            }, onWord: { word, frame in
                wordFrame = frame
                model.openWord = word
            })
            .id(PagesID(model: ObjectIdentifier(model), round: model.round))
            .popover(
                item: Binding(get: { model.piece }, set: { model.piece = $0 }),
                attachmentAnchor: .rect(.rect(loopFrame))
            ) { piece in
                PieceMenu(
                    isOnBoard: model.isBoard, hasMaps: model.maps != nil && model.map == nil, hasWriting: !model.writing(in: piece).isEmpty,
                    hasWords: model.printedWords(in: piece) != nil, tint: model.canHighlight ? .some(model.tint(of: piece)) : nil
                ) { tint in
                    colour(piece, tint)
                } onChoose: { choose($0, for: piece) }
            }
            .popover(
                item: Binding(get: { model.openWord }, set: { model.openWord = $0 }),
                attachmentAnchor: .rect(.rect(wordFrame))
            ) { word in
                if let maps = model.maps {
                    WordMeaningView(link: word, folder: maps.folder(of: word.map).url, canStudy: onStudy != nil) { choose($0, for: word, maps) }
                }
            }
            .modifier(MapChrome(
                model: model, onStudy: onStudy, onCard: { makeCard(of: $0) },
                onSlide: { grant(.source($0)) }, onTomorrow: { askTomorrow($0) },
                onDone: { show(message: $0, undo: $1) }
            ))
            // On an iPhone the pens or the bar of a map lie along the
            // lower edge.
            .overlay(alignment: isWide || (model.mode != .write && model.openDerivation == nil && (model.map == nil || sizeClass != .compact)) ? .bottomTrailing : .topTrailing) {
                if model.isBoard, !model.isLooping { BoardZoomBar(model: model) }
            }
            .overlay(alignment: .bottomLeading) {
                StudyClock(clock: $model.clock)
                    .padding(.bottom, model.large == nil ? model.tools.room : 0)
            }
            .overlay(alignment: .top) { if model.isLooping { loopHint } }
            .overlay(alignment: .top) { if model.mode == .test, !model.isLooping, model.map == nil, model.found == nil { testHint } }
            .overlay(alignment: .top) {
                if let found = model.found, !model.isLooping { FoundBar(model: model, found: found) { show(.pages) } }
            }
            if let derivation = model.openDerivation {
                Divider()
                DerivationPanel(
                    model: model, derivation: derivation, onMakeCard: { makeCard(from: derivation) },
                    onPutOnMap: model.maps == nil || model.map != nil ? nil : { mapPiece = Piece(id: UUID(), page: derivation.page, rect: derivation.rect) }
                )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// The map while it is a list or a wall.
    private var styled: MapModel? { model.map.flatMap { $0.style == .map || model.mode == .test ? nil : $0 } }

    private func askTomorrow(_ notes: [Int64]) {
        guard let cards = model.cards else { return }
        Task {
            guard let count = await cards.askTomorrow(notes.map { NoteID($0) }) else { return }
            show(message: L("\(count) cards come tomorrow"), undo: count == 0 ? nil : { Task { await cards.undoLast() } })
        }
    }

    private var loopHint: some View {
        DocumentHint(model.map?.picksBoxes == true ? L("Draw a loop around the boxes you want") : L("Draw a loop around a piece")) {
            Button(L("Cancel")) { model.isLooping = false }
        }
    }

    /// Without covers there is nothing to test, so it says how to make one.
    @ViewBuilder
    private var testHint: some View {
        if model.index.covers.isEmpty {
            DocumentHint(L("Nothing is covered yet")) {
                Button(L("Cover a Piece")) { model.isLooping = true }
            }
        } else if !model.liftedCovers.isEmpty {
            DocumentHint(L("\(model.liftedCovers.count) of \(model.index.covers.count) shown")) {
                Button(L("Hide All Again")) { model.hideAllAgain() }
            }
        }
    }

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
                    Button(L("AI Pen"), systemImage: "lasso.and.sparkles") { model.isLooping.toggle() }
                        .accessibilityIdentifier("subjects.loop")
                }
            } else if model.typing != nil {
                Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.undo() }
                Button(L("Redo"), systemImage: "arrow.uturn.forward") { model.redo() }
            }
            // A lecture that was watched here before is one tap away.
            if canShowVideo, sizeClass != .compact, video != nil || model.hasVideo { videoButton }
            if canAdd, sizeClass != .compact {
                Menu { newPageItems } label: { Label(L("Add"), systemImage: "plus") }
                    .accessibilityIdentifier("notebook.add")
            }
            if let cards = model.cards, sizeClass != .compact {
                Button { showCards() } label: { cardsLabel(cards) }
                    .accessibilityIdentifier("subjects.cards")
                    .popover(item: $cardsPage) { pageCards(cards, page: $0.id) }
            }
            menu
                .popover(item: $paperPage) { page in
                    PaperPanel(model: model, page: page.id) { error = $0.localizedDescription }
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
        perform {
            guard let before = try model.goBack(to: version) else { return }
            show(message: L("Back to how it was: \(OlderWriting.text(version.date))")) {
                perform { _ = try model.goBack(to: before) }
            }
        }
    }

    // MARK: Video

    private var canShowVideo: Bool { model.subjectFolder != nil && !model.isBoard && model.map == nil }

    private var videoButton: some View {
        Button(video == nil ? L("Lecture Video") : L("Close Video"), systemImage: video == nil ? "play.rectangle" : "play.slash") {
            if video == nil { video = LectureVideoModel(document: model) } else { closeVideo() }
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
        present(maker, for: moment.page)
    }

    /// Before the document goes away. The timer saves too, but then someone
    /// may still be typing.
    private func finish() {
        model.map?.endNaming()
        model.draft?.save()
        model.save()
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
            present(CardMakerModel(deckID: model.deckID), for: page)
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
                if canAdd { Menu(L("Add"), systemImage: "plus") { newPageItems } }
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
            }
            // Otherwise it has its button in the bar.
            if canShowVideo, sizeClass == .compact || !(video != nil || model.hasVideo) { videoButton }
            if let maps = model.maps { mapItems(maps) }
            Section {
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
                if !model.isBoard { spaceItems }
                if model.mode != .write { helpers }
            }
            Section {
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
                if let kind = model.file.kind {
                    Button(kind.colourItem, systemImage: kind == .pages ? "book.closed" : "paintpalette") { changesCover = true }
                }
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

    @ViewBuilder
    private var helpers: some View {
        Toggle(isOn: Binding(get: { model.draft != nil }, set: { _ in model.toggleDraft() })) {
            Label(L("Draft Paper"), systemImage: "note")
        }
        .accessibilityIdentifier("subjects.draft")
        Toggle(isOn: Binding(get: { model.clock != nil }, set: { startClock($0) })) { Label(L("Clock"), systemImage: "stopwatch") }
            .accessibilityIdentifier("subjects.clock")
    }

    /// Behind the three dots of the pens.
    @ViewBuilder
    private var writingItems: some View {
        if model.map != nil {
            Button(L("Choose Several Boxes"), systemImage: "checkmark.circle") { model.pickBoxes() }
                .accessibilityIdentifier("map.select")
        }
        Section {
            helpers
            Toggle(isOn: Binding(get: { model.large != nil }, set: { _ in model.toggleLarge() })) {
                Label(L("Write in Large"), systemImage: "plus.magnifyingglass")
            }
            .accessibilityIdentifier("subjects.large")
        }
        Section {
            if model.map == nil {
                Toggle(isOn: $turnsIntoType) { Label(L("Turn Into Type While I Write"), systemImage: "textformat") }
                    .accessibilityIdentifier("subjects.liveType")
            } else {
                Toggle(isOn: $drawsBoxes) { Label(L("Draw Boxes and Lines"), systemImage: "rectangle.connected.to.line.below") }
                    .accessibilityIdentifier("map.pen.draws")
                Toggle(isOn: $turnsBoxesIntoType) { Label(L("Turn Boxes Into Type"), systemImage: "textformat") }
                    .accessibilityIdentifier("map.pen.types")
            }
        }
    }

    private func startClock(_ isOn: Bool) {
        var new = ExamClock(limit: nil)
        new.start()
        model.clock = isOn ? new : nil
    }

    private func keep(_ draft: DraftPaper) {
        perform {
            let name = try model.keep(draft)
            draft.replace(with: PKDrawing())
            model.toggleDraft()
            show(message: name.map { L("Kept in this folder as “\($0)”") } ?? L("It is a page of this notebook now"))
        }
    }

    /// From the slides to their map, and from the map to its slides.
    @ViewBuilder
    private func mapItems(_ maps: SubjectMaps) -> some View {
        if let map = model.map {
            if model.mode != .test { MapStylePicker(map: map) }
            Section {
                if let onStudy {
                    let cards = map.cards(below: [map.map.middle.id])
                    if !cards.isEmpty {
                        Button(L("Study the \(cards.count) Cards of This Map"), systemImage: "play") { model.study(cards, onStudy) }
                            .accessibilityIdentifier("map.studyAll")
                    }
                }
                if let about = map.map.about {
                    Button(L("Go to “\(about.name)”"), systemImage: "doc.richtext") { grant(.source(about)) }
                        .accessibilityIdentifier("map.lecture")
                }
                if model.cards != nil {
                    Button(L("Make Cards From This Map…"), systemImage: "rectangle.stack.badge.plus") { map.cardsWish = .init() }
                        .accessibilityIdentifier("map.cards")
                }
            }
            if model.mode != .test {
                Section {
                    Button(L("Shape of the Map…"), systemImage: "list.bullet.indent") {
                        map.stopChoosing()
                        mapPanel = .shape
                    }
                    .accessibilityIdentifier("map.shape")
                    Button(L("What I See…"), systemImage: "eye") { mapPanel = .look }
                        .accessibilityIdentifier("map.look")
                    Button(L("Tidy Up the Map"), systemImage: "wand.and.stars") { map.setTidy(true) }
                        .disabled(map.map.isTidy)
                        .accessibilityIdentifier("map.tidy")
                }
            }
        } else if !model.isNotebook {
            Section {
                Button(L("Map of This Lecture"), systemImage: NotebookKind.map.symbol) {
                    if let file = maps.map(about: model.identity) { grant(.source(maps.source(of: file))) } else { makesMap = true }
                }
                .accessibilityIdentifier("subjects.lectureMap")
            }
        }
    }

    @ViewBuilder
    private var pageItems: some View {
        let isBookmarked = model.index.bookmarks.contains(model.currentPage)
        Button(
            isBookmarked ? L("Remove Bookmark") : L("Bookmark This Page"),
            systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
        ) { model.toggleBookmark(model.currentPage) }
        Button(L("Pages, Highlights and Search"), systemImage: "square.grid.2x2") { show(.pages) }
            .keyboardShortcut("f", modifiers: .command)
            .accessibilityIdentifier("subjects.pages")
    }

    @ViewBuilder
    private var spaceItems: some View {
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
    private var newItems: some View {
        Section(model.map != nil ? L("On This Map") : model.isBoard ? L("On This Board") : L("On This Page")) {
            if let map = model.map {
                Button(L("New Box"), systemImage: "plus.rectangle") { map.addChild() }
                    .accessibilityIdentifier("map.new")
            }
            Button(L("Text"), systemImage: "character.textbox") { model.addText() }
                .accessibilityIdentifier("subjects.add.text")
            Button(L("Sticky Note"), systemImage: "note.text") { model.addNote() }
                .accessibilityIdentifier("subjects.add.note")
            Button(L("Formula…"), systemImage: "function") {
                grant(.formula(model.middleSpot, item: nil))
            }
            .accessibilityIdentifier("subjects.add.formula")
            Menu(L("Picture"), systemImage: "photo") { PageSourceButtons(isPicture: true) { choose($0, isForPicture: true) } }
            Button(L("Paste"), systemImage: "doc.on.clipboard") {
                perform { if try !model.paste() { show(message: L("There is nothing to paste")) } }
            }
            .accessibilityIdentifier("subjects.add.paste")
        }
        if model.isNotebook, !model.isBoard { newPageItems }
    }

    @ViewBuilder
    private var newPageItems: some View {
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
        show(message: L("\(gone.count) pages deleted")) { model.restorePages(gone) }
    }

    // MARK: Items

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }

    private func grant(_ wish: ItemWish) {
        switch wish {
        case .formula(let spot, let item):
            var tex = ""
            if case .formula(let old, _) = item?.content { tex = old }
            formula = FormulaSheet.Request(tex: tex) { tex, picture in
                perform {
                    if let item { try model.change(item, to: tex, picture: picture) } else { try model.addFormula(tex, picture: picture, at: spot) }
                }
            }
        case .formulaInWords(let item, let place, let old):
            model.endTyping()
            formula = FormulaSheet.Request(tex: old?.tex ?? "") { tex, picture in
                perform { try model.put(tex, picture: picture, in: item, at: place, replaces: old != nil) }
            }
        case .card(let item):
            if let words = item.text {
                present(CardMakerModel(deckID: model.deckID, words: words), for: item.page, rect: item.rect)
            } else {
                present(CardMakerModel(deckID: model.deckID) { [model] in
                    await model.picture(page: item.page, rect: item.rect)
                }, for: item.page, rect: item.rect)
            }
        case .source(let source):
            model.save()
            perform {
                guard let open = model.openSource else { return }
                let new = try open(source, model.openDocuments)
                if new !== model { onOpen(new) }
            }
        case .lectureMap(let source):
            model.save()
            perform {
                guard let open = model.openSource else { return }
                let new = try open(source, model.openDocuments)
                new.asksForMap = true
                if new !== model { onOpen(new) }
            }
        }
    }

    private func choose(_ choice: WordMeaningView.Choice, for word: WordLink, _ maps: SubjectMaps) {
        model.openWord = nil
        switch choice {
        case .slide(let source): grant(.source(source))
        case .map: grant(.source(maps.source(of: word.map, box: word.id)))
        case .study: if let onStudy { model.study(word.box.cards, onStudy) }
        }
    }

    // MARK: Pieces

    private func colour(_ piece: Piece, _ tint: HighlightTint?) {
        model.piece = nil
        if let tint { model.highlight(piece, tint) } else if let id = piece.highlight { model.removeHighlight(id) }
    }

    private func choose(_ choice: PieceMenu.Choice, for piece: Piece) {
        switch choice {
        case .explain, .solve, .ask:
            model.piece = nil
            // The name of the folder says what it is about.
            let new = AskModel(choice.question, piece: piece, topic: model.subject) { [model] in
                await model.picture(page: piece.page, rect: piece.rect)
            }
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                asked = new
            }
        case .card where !piece.text.isEmpty:
            model.piece = nil
            present(CardMakerModel(deckID: model.deckID, words: TypedText(plain: piece.text)), for: piece.page, rect: piece.rect)
        case .copyWords:
            UIPasteboard.general.string = model.printedWords(in: piece)?.text
            model.piece = nil
            show(message: L("Copied"))
        case .card:
            model.piece = nil
            present(CardMakerModel(deckID: model.deckID) { [model] in
                await model.picture(page: piece.page, rect: piece.rect)
            }, for: piece.page, rect: piece.rect)
        case .summary:
            model.piece = nil
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                summary = SummaryModel(piece: piece)
            }
        case .map:
            model.piece = nil
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                mapPiece = piece
            }
        case .type:
            let maker = TypeMakerModel(strokes: model.writing(in: piece), page: piece.page, isDark: false)
            model.piece = nil
            Task {
                // A sheet can only come once the menu at the loop is gone.
                try? await Task.sleep(for: .milliseconds(400))
                typeMaker = maker
            }
        case .write: model.writeBeside(piece)
        case .cover:
            model.cover(piece)
            show(message: L("Covered in Test"))
        case .copy, .share:
            model.piece = nil
            Task {
                guard let picture = await model.picture(page: piece.page, rect: piece.rect) else { return }
                if choice == .share {
                    shared = Shared(item: picture)
                } else {
                    ItemClipboard.copy(picture, from: model.source(of: piece))
                    show(message: L("Copied. Put it on any page or board with + and Paste."))
                }
            }
        }
    }

    /// To the card with the piece as its question, or to the map with both.
    private func goOn(with summary: SummaryModel, _ goal: SummarySheet.Goal) {
        let piece = summary.piece
        switch goal {
        case .card:
            Task {
                let answer = await summary.answer()
                let maker = CardMakerModel(deckID: model.deckID, answer: answer.text.isEmpty ? summary.pen.ink : PKDrawing()) { [model] in
                    await model.picture(page: piece.page, rect: piece.rect)
                }
                if !answer.text.isEmpty {
                    maker.answerKind = .typed
                    maker.answerText = answer.text
                    maker.answerPicture = answer.picture
                }
                present(maker, for: piece.page, rect: piece.rect)
            }
        case .map:
            mapSummary = summary
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                mapPiece = piece
            }
        }
    }

    /// The answer becomes a card with the piece as its question, or typed words
    /// below the piece.
    private func goOn(with asked: AskModel, _ goal: AskSheet.Goal) {
        let piece = asked.piece
        switch goal {
        case .card(let answer, let question):
            let maker = CardMakerModel(deckID: model.deckID) { [model] in await model.picture(page: piece.page, rect: piece.rect) }
            maker.answerKind = .typed
            maker.answerText = answer.forCard
            // “Explain” is no question for a card, but my own words are.
            if asked.isOwn(question) { maker.questionText = question }
            present(maker, for: piece.page, rect: piece.rect)
        case .page(let text): model.put(text, below: piece)
        }
    }

    /// The formula is the question and what was written beside it the answer.
    private func makeCard(from derivation: Derivation) {
        let ink = model.drawing(for: .derivation(derivation.id)), reading = model.folder.reading(of: derivation.id)
        present(CardMakerModel(deckID: model.deckID, answer: ink, reading: reading) { [model] in
            await model.picture(page: derivation.page, rect: derivation.rect)
        }, for: derivation.page, rect: derivation.rect)
    }

    /// The name of a box is the question, and what is in it the answer.
    private func makeCard(of box: MapBox) {
        let maker = CardMakerModel(deckID: model.deckID, box: box, folder: model.folder.url)
        present(maker, for: 0)
        guard let cards = model.cards else { return }
        maker.link = CardPageLink(title: L("Put It in This Box")) { [model] note in
            guard let map = model.map else { return }
            map.change { $0.change(box.id) { $0.cards.append(note.rawValue) } }
            await cards.link(note, to: 0, rect: map.plan.rects[box.id] ?? .null, box: box.id, in: model)
        }
    }

    /// A sheet can only come once the menu at the loop is gone.
    private func present(_ maker: CardMakerModel, for page: Int, rect: CGRect = .null) {
        if let cards = model.cards {
            maker.link = CardPageLink(title: model.map != nil ? L("Link to This Map") : model.isBoard ? L("Link to This Board") : L("Link to Page \(page + 1)")) { [model] in
                await cards.link($0, to: page, rect: rect, in: model)
            }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            cardMaker = maker
        }
    }

    private func show(message text: String, undo: (() -> Void)? = nil) {
        self.undo = undo
        message = text
        messageID += 1
    }

    private func show(_ tab: DocumentContentsSheet.Tab) {
        contents = tab
        showsContents = true
    }

    private func exportText(of map: MapModel) {
        map.endNaming()
        perform {
            let url = URL.temporaryDirectory.appending(path: "\(model.file.name).opml")
            try Data(MapText.opml(map.map).utf8).write(to: url, options: .atomic)
            shared = Shared(item: url)
        }
    }

    private func export(asPicture: Bool = false) async {
        isExporting = true
        defer { isExporting = false }
        model.save()
        do {
            let url = try await model.export()
            shared = Shared(item: asPicture ? try await PagePicture.file(from: url) : url)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
