//
//  DocumentModel.swift
//  SubjectsFeature
//

import AnkiKit
import AppCore
import Foundation
import Handwriting
import Observation
import PDFKit
import PencilKit
import Theme
import UIKit

/// A place to scroll to. A new `id` asks again for the same place.
struct PageTarget: Equatable {
    var id: Int
    var page: Int
    var rect: CGRect?
}

/// What someone draws a loop for: to ask about the piece, to hide it, or to make
/// it the question or the answer of a card.
enum LoopGoal { case ask, cover, question, answer }

/// An open document or notebook: its pages, everything written on them and the
/// derivations. A PDF is only ever read.
@Observable @MainActor
final class DocumentModel: Identifiable {
    private(set) var file: SubjectFile
    let subject: Subject.ID
    private(set) var folder: WritingFolder
    /// After it has left the screen.
    @ObservationIgnored var onClosed: (() -> Void)?
    let tools: WritingTools
    @ObservationIgnored let renderer = PageRenderer()

    private(set) var layout: PaperLayout
    private(set) var index: WritingIndex
    private(set) var openDerivation: Derivation?
    private(set) var target: PageTarget?
    /// The frame around what was gone to last. It goes away by itself.
    private(set) var pointed: Spot?
    @ObservationIgnored private var pointing: Task<Void, Never>?
    private(set) var currentPage = 0
    /// Derivations with something on their paper, as far as they were opened.
    private(set) var writtenDerivations: Set<UUID> = []
    /// Its steps stay hidden until they were written again from memory.
    var testedDerivation: UUID?
    /// The next stroke is a loop around a piece of a slide.
    var isLooping = false {
        didSet {
            guard !isLooping else { return }
            map?.picksBoxes = false
            loopGoal = .ask
            bringBackCard()
            liveType?.resumeIfNeeded()
        }
    }
    /// What the next loop is for.
    private(set) var loopGoal = LoopGoal.ask
    /// The card that was begun here. Its answer is still to be circled.
    @ObservationIgnored private(set) var cardInWaiting: CardMakerModel?
    /// The files on the screen that wait for one loop together, when it is not
    /// this one and the one beside it.
    @ObservationIgnored var loopsWith: (() -> [DocumentModel])?
    /// The others are behind it, so it can't leave the hint to them.
    @ObservationIgnored var isAloneInFront = false
    /// What was chosen last, until its menu is closed.
    var piece: Piece?
    /// The questions about what was looped with the AI pen, while their window
    /// is open.
    var asked: AskModel? {
        didSet { if oldValue !== asked { oldValue?.stop() } }
    }
    private(set) var mode = DocumentMode.write
    /// Covers that were lifted in this test.
    private(set) var liftedCovers: Set<UUID> = []
    /// The item with the frame around it.
    var chosenItem: UUID? {
        didSet {
            addsMore = false
            if chosenItem != nil { picked = nil }
        }
    }
    enum Keys {
        static let hands = "hands.knows"
        static let change = "hands.change.knows"
    }

    /// A notebook can keep its own choice. New notebooks use the last choice.
    var alignsLetters: Bool {
        get { index.alignsLetters ?? UserDefaults.standard.bool(forKey: Self.alignLettersKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.alignLettersKey)
            changeIndex { $0.alignsLetters = newValue }
        }
    }

    private static let alignLettersKey = "subjects.writing.alignLetters"

    /// Someone used the pen since it was opened.
    var hasWritten = false
    /// The next frame comes with its menu.
    @ObservationIgnored var opensPickMenu = false
    /// Another thing that someone taps comes into the same frame.
    var addsMore = false
    /// Several things in one frame, or handwriting.
    var picked: Picked? {
        didSet {
            if picked != nil { tools.holder = self } else if tools.holder === self { tools.holder = nil }
            if picked == nil { liveType?.resumeIfNeeded() }
        }
    }
    var typing: TypingState? {
        didSet { if typing == nil { liveType?.resumeIfNeeded() } }
    }
    var wish: ItemWish?
    var saveError: String?
    /// Where new cards go first.
    let deckID: DeckID?
    /// The boxes of a map.
    private(set) var map: MapModel?
    /// The cards of its pages, when it is in a folder.
    var cards: DocumentCards?
    /// What someone looked for, until they close it.
    var found: FoundWords?
    /// What is written by hand, once someone looked for something.
    @ObservationIgnored var inkWords: [SearchDocument.Own] = []
    /// The lecture video that someone wants to see at once.
    @ObservationIgnored var startsVideo: VideoStart?
    /// The maps of its folder.
    @ObservationIgnored var maps: SubjectMaps?
    /// What is on one of them already, in the words of the slides.
    let words = WordLinks()
    /// The one that shows what it means.
    var openWord: WordLink?
    /// Opens the document that a piece is from.
    @ObservationIgnored var openSource: ((PageItem.Source, _ open: [DocumentModel], WritingTools?) throws -> DocumentModel)?
    /// The folder of its subject. The videos of its lecture can be there.
    @ObservationIgnored var subjectFolder: URL?
    /// Beside this one, with the same pens.
    private(set) var second: DocumentModel?
    /// The second one was touched last.
    private(set) var secondIsInFront = false
    /// The first file, when this is the second.
    @ObservationIgnored private(set) weak var host: DocumentModel?
    /// Finds and opens the files that can lie beside this one.
    @ObservationIgnored var seconds: SecondFileSource?
    /// Was beside this one when it left the screen.
    @ObservationIgnored var leftSecond: SubjectFile.ID?
    /// Closing this document goes back to the one with the piece on it.
    @ObservationIgnored var origin: DocumentModel?
    /// Off where the pages only lie beside something else: the document opens
    /// again where it was read last.
    @ObservationIgnored var keepsPlace = true
    /// It was opened to make its map.
    @ObservationIgnored var asksForMap = false
    /// Where its close button leads, when that is not its folder.
    @ObservationIgnored var closeTitle: String?
    /// Set by the pages on screen: what is in their middle, and what the undo
    /// button takes back.
    @ObservationIgnored var middle: (() -> PageSpot?)?
    /// Where a piece is on the screen.
    @ObservationIgnored var place: ((Piece) -> CGRect)?
    @ObservationIgnored var history: ((InkKey) -> UndoManager?)?
    /// The same, and the undo button stays with the page it is on.
    @ObservationIgnored var steps: ((InkKey) -> UndoManager?)?
    /// Writing that can be one of the formulas on the cards.
    @ObservationIgnored let questions = FormulaQuestions()
    /// How the app reads an equation that is not type yet.
    @ObservationIgnored let preview = WritingPreview()
    /// While lines turn into type by themselves, and while someone changes
    /// typed words in their own writing.
    var liveType: LiveType?
    /// Around that writing.
    var openWriting: [Spot] = [] {
        didSet { if !openWriting.isEmpty { UserDefaults.standard.set(true, forKey: Keys.change) } }
    }

    /// Draws old pictures of formulas again, once.
    @ObservationIgnored let repair = FormulaRepair()
    /// Draws the formulas in Markdown that someone pastes.
    @ObservationIgnored let formulas = FormulaPage()
    /// Whether the hidden page that draws them is on screen.
    private(set) var needsPasteFormulas = false

    /// Words from another app. Markdown gets its look, and its formulas their
    /// pictures when they can be drawn.
    func typedMarkdown(_ source: String) async -> TypedText {
        await typedMarkdown(MarkdownText.parse(source), source: source)
    }

    func typedMarkdown(_ answer: AnswerText, source: String) async -> TypedText {
        guard MarkdownText.isRich(answer) else { return TypedText(plain: MarkdownText.normalized(source)) }
        let hasFormula = MarkdownText.hasFormula(answer)
        if hasFormula {
            needsPasteFormulas = true
            await Task.yield()
        }
        return await MarkdownText.typed(answer, pictures: hasFormula ? formulas : nil, folder: hasFormula ? folder : nil)
    }

    func setLiveType(_ isOn: Bool) {
        if let liveType { liveType.turnsNew = isOn } else if isOn { liveType = LiveType(model: self) }
        if !isOn { preview.hide() }
    }

    /// Shows ink that did not come from the pen.
    @ObservationIgnored var showInk: ((InkKey, PKDrawing) -> Void)?
    /// Ink that is type from now on, where it lay.
    @ObservationIgnored var melt: ((InkKey, PKDrawing) -> Void)?
    @ObservationIgnored var zoomBoard: ((BoardZoom) -> Void)?
    @ObservationIgnored var undoTyping: ((_ isRedo: Bool) -> Void)?

    /// Its password is not known yet.
    private(set) var isLocked = false
    /// Of the pages, on the screen only.
    var colour = PrintColour.white { didSet { if colour != oldValue { map?.paperChanged() } } }
    /// What someone chose only for this document.
    private(set) var ownColour: PageColour?
    /// Paper in front of the pages, to try something out.
    var draft: DraftPaper?
    /// How long someone works on it.
    var clock: ExamClock?
    /// One more every time that everything was replaced on disk.
    private(set) var round = 0

    /// `nil` for a notebook.
    @ObservationIgnored let document: PDFDocument?
    @ObservationIgnored private var slides: [CGSize]
    @ObservationIgnored private var ink: [InkKey: PKDrawing] = [:]
    @ObservationIgnored private var unsaved: Set<InkKey> = []
    @ObservationIgnored private var isIndexUnsaved = false
    /// Its folder is gone, so nothing may be written there any more.
    @ObservationIgnored private var isDropped = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(
        file: SubjectFile, folder: WritingFolder, tools: WritingTools = WritingTools(), deckID: DeckID? = nil, subject: Subject.ID = ""
    ) {
        self.file = file
        self.subject = subject
        self.deckID = deckID
        self.folder = folder
        self.tools = tools
        let document = file.isNotebook ? nil : PDFDocument.opened(file.url)
        isLocked = document?.isLocked == true
        self.document = document
        var index = file.isNotebook ? folder.loadNotebook() : folder.loadIndex()
        folder.history?.thin()
        folder.dropOldPages(of: &index)
        folder.dropUnusedItemFiles(of: index)
        let slides = Self.slides(of: document)
        index.makeRoom(forPrinted: slides.count)
        self.index = index
        self.slides = slides
        layout = Self.layout(of: index, slides: slides)
        ownColour = index.colour
        colour = PageColour.shownNow(index.colour)
        if layout.pages.indices.contains(index.lastPage) {
            currentPage = shownPage(index.lastPage)
            target = PageTarget(id: 0, page: currentPage)
        }
        preview.tools = tools
        preview.onChange = { [weak self] page in
            guard let self else { return }
            if let map { map.pen.signChanged() } else { liveType?.signChanged(on: page) }
        }
        preview.onAccept = { [weak self] page, marks in
            guard let self else { return }
            liveType?.acceptPreview(on: page, marks: marks)
        }
        guard index.map != nil, layout.isBoard else { return }
        map = MapModel(model: self)
        map?.fit()
    }

    /// Reads everything again, after an older version came back.
    func reload() {
        saving?.cancel()
        saving = nil
        unsaved = []
        isIndexUnsaved = false
        ink = [:]
        writtenDerivations = []
        openDerivation = nil
        stopPointing()
        liftedCovers = []
        isLooping = false
        piece = nil
        stopChoosing()
        typing = nil
        found = nil
        var index = file.isNotebook ? folder.loadNotebook() : folder.loadIndex()
        index.makeRoom(forPrinted: slides.count)
        self.index = index
        ownColour = index.colour
        colour = PageColour.shownNow(index.colour)
        layout = Self.layout(of: index, slides: slides)
        round += 1
        show(page: min(currentPage, max(pageCount - 1, 0)))
        map = index.map != nil && layout.isBoard ? MapModel(model: self) : nil
        map?.fit()
        updateTools()
    }

    /// While something else is in front of its pages.
    func pauseTools(_ isPaused: Bool) {
        // Two files side by side share their pens.
        if let host { return host.pauseTools(isPaused) }
        tools.setInUse(!isPaused && (needsPens || second?.needsPens == true))
    }

    private var needsPens: Bool { mode == .write || openDerivation != nil || draft != nil }

    // MARK: The second file

    func set(second new: DocumentModel?) {
        second = new
        if new == nil { secondIsInFront = false }
        new?.host = self
        new?.setMode(modeOfSecond)
        updateTools()
    }

    func setSecondInFront(_ isInFront: Bool) { secondIsInFront = isInFront }

    /// A test is about the first file. The second one can still be read.
    private var modeOfSecond: DocumentMode { mode == .write ? .write : .read }

    private static func slides(of document: PDFDocument?) -> [CGSize] {
        guard let document, !document.isLocked else { return [] }
        return (0..<document.pageCount).map { PaperLayout.slide(for: document.page(at: $0)?.shownSize ?? .zero) }
    }

    /// - Returns: whether this is the password.
    func unlock(with password: String, keeps: Bool) -> Bool {
        guard let document, document.unlock(withPassword: password), !document.isLocked else { return false }
        PDFPasswords.shared.add(password, keeps: keeps)
        slides = Self.slides(of: document)
        index.makeRoom(forPrinted: slides.count)
        layout = Self.layout(of: index, slides: slides)
        isLocked = false
        if layout.pages.indices.contains(index.lastPage) { show(page: index.lastPage) }
        return true
    }

    private static func layout(of index: WritingIndex, slides: [CGSize]) -> PaperLayout {
        if let notebook = index.notebook, notebook.isBoard { return PaperLayout(board: notebook.pages[0].size) }
        let side = index.side ?? SidePaper()
        if let pages = index.notebook?.pages { return PaperLayout(slides: pages.map(\.size), space: index.space, side: side) }
        let all = allPages(of: index, printed: slides.count), shown = all.filter { !index.hidden.contains($0) }
        // In a file that became shorter perhaps only hidden pages are left.
        let order = shown.isEmpty ? all : shown
        guard let own = index.own, !slides.isEmpty else { return PaperLayout(slides: slides, space: index.space, side: side, order: order) }
        let nothing = CGSize(width: PaperLayout.pageWidth, height: 0)
        let missing = Array(repeating: nothing, count: max(own.first - slides.count, 0))
        return PaperLayout(
            slides: slides + missing + own.places.map { $0.page?.size ?? nothing }, space: index.space, side: side, order: order
        )
    }

    /// Every number of a page is below it.
    var pageCount: Int { layout.pages.count }
    /// Without the own pages between those of a PDF.
    var printedCount: Int { isNotebook ? pageCount : slides.count }
    var isNotebook: Bool { index.notebook != nil }
    /// "Page 3a of 40".
    var pageTitle: String { L("Page \(index.name(of: currentPage)) of \(printedCount)") }
    /// The printed page that is open, or the one in front of an own page.
    var currentSlide: Int { index.slide(at: currentPage) }

    func key(of page: Int) -> InkKey { index.key(of: page) }

    /// Of all documents, before someone chose another one here. "Only this one"
    /// gives it back to the others.
    @ObservationIgnored var colourOfOthers: PageColour?

    /// - Parameter new: `nil` for the one of all documents.
    func setOwnColour(_ new: PageColour?) {
        guard new != ownColour else { return }
        ownColour = new
        colour = PageColour.shownNow(new)
        changeIndex { $0.colour = new }
    }

    func look(of page: Int) -> PageLook {
        var look = index.look(of: page, size: layout.slides[page], document: file.url, folder: folder.url)
        look.colour = colour
        return look
    }

    /// With everything that was put on it.
    func fullLook(of page: Int) -> PageLook {
        var look = index.fullLook(of: page, size: layout.slides[page], document: file.url, folder: folder.url)
        if look.map != nil, let map {
            look.known = map.known
            look.inside = map.inside
        }
        return look
    }

    // MARK: Ink

    func drawing(for key: InkKey) -> PKDrawing {
        if let drawing = ink[key] { return drawing }
        var drawing = PKDrawing()
        if let data = folder.ink(key) {
            do {
                drawing = try PKDrawing(data: data)
            } catch {
                folder.setAside(key)
            }
        }
        ink[key] = drawing
        return drawing
    }

    func record(_ drawing: PKDrawing, for key: InkKey) {
        ink[key] = drawing
        unsaved.insert(key)
        if let page = preview.shown?.page, self.key(of: page) == key { preview.inkChanged(drawing, on: page) }
        noteWhetherWritten(key)
        checkPicked()
        saveSoon()
    }

    private func noteWhetherWritten(_ key: InkKey) {
        guard case .derivation(let id) = key else { return }
        let isWritten = !drawing(for: key).strokes.isEmpty
        guard isWritten != writtenDerivations.contains(id) else { return }
        if isWritten { writtenDerivations.insert(id) } else { writtenDerivations.remove(id) }
    }

    /// About a second after a stroke, between two strokes.
    private func saveSoon() {
        guard saving == nil else { return }
        saving = Task { [weak self] in
            repeat { try? await Task.sleep(for: .seconds(1)) } while !Task.isCancelled && self?.tools.isWriting == true
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    /// Writes everything that is not on disk yet. What fails stays unsaved and
    /// is tried again with the next stroke.
    /// The file has another name now, and everything is saved there.
    func moved(to new: SubjectFile, _ folder: WritingFolder) {
        file = new
        self.folder = folder
    }

    /// What the middle box calls a map that has no name of its own yet.
    var nameOfMap: String? {
        guard let map = index.map, map.usualName == file.name else { return nil }
        let words = map.middle.title.split(whereSeparator: \.isWhitespace)
        // The name of a file can't be as long as a sentence.
        var name = ""
        for word in words {
            guard name.count + word.count < 60 else { break }
            name += name.isEmpty ? String(word) : " " + word
        }
        return SubjectFiles.cleaned(name)
    }

    func save() {
        saving?.cancel()
        saving = nil
        guard !isDropped else { return }
        do {
            for key in unsaved {
                let drawing = drawing(for: key)
                try folder.save(drawing.strokes.isEmpty ? nil : drawing.dataRepresentation(), for: key)
                unsaved.remove(key)
            }
            if isIndexUnsaved {
                try folder.save(index)
                isIndexUnsaved = false
            }
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    /// Everything that was written on it goes.
    func drop() {
        saving?.cancel()
        isDropped = true
        try? FileManager.default.removeItem(at: folder.url)
    }

    /// A copy is changed: whoever changes it may read the index meanwhile. Both
    /// at once on the same one stops the app.
    func changeIndex(_ change: (inout WritingIndex) -> Void) {
        var new = index
        change(&new)
        index = new
        isIndexUnsaved = true
        saveSoon()
    }

    /// For changes to the pages themselves: their number, order, size or paper.
    func changePages(_ change: (inout WritingIndex) -> Void) {
        changeIndex(change)
        layout = Self.layout(of: index, slides: slides)
        liftedCovers.formIntersection(index.covers.map(\.id))
        if let open = openDerivation {
            openDerivation = index.derivations.first { $0.id == open.id } ?? map?.shownDerivation(open.id)
            updateTools()
        }
        // What was looped may be on another page now.
        piece = nil
        if item(chosenItem) == nil { chosenItem = nil }
        picked = nil
        if item(typing?.item) == nil { typing = nil }
        currentPage = shownPage(index.lastPage)
    }

    /// Deletes pages for good. They are in the list of the deleted ones.
    func dropDeletedPages(_ ids: Set<UUID>) {
        save()
        for id in ids {
            ink[.sheet(id)] = nil
            unsaved.remove(.sheet(id))
        }
        folder.dropPages(ids, of: &index)
    }

    // MARK: Pages

    func pageBecameCurrent(_ page: Int) {
        guard page != currentPage else { return }
        currentPage = page
        if keepsPlace { changeIndex { $0.lastPage = page } }
    }

    /// An own page that was deleted is gone, but the one in front of it is not.
    /// After a hidden one comes the next.
    private func shownPage(_ page: Int) -> Int {
        let page = min(max(page, 0), max(pageCount - 1, 0))
        if layout.order.contains(page) { return page }
        let near = index.place(of: isHidden(page) ? page : min(index.slide(at: page), max(printedCount - 1, 0)))
        return layout.order.first { index.place(of: $0) >= near } ?? layout.order.last ?? 0
    }

    func show(page: Int, rect: CGRect? = nil) {
        let place = shownPage(page), rect = place == page ? rect : nil, page = place
        target = PageTarget(id: (target?.id ?? 0) + 1, page: page, rect: rect)
        point(at: rect.map { Spot(page: page, rect: $0) })
    }

    /// A place on a page with a frame around it.
    struct Spot: Equatable {
        let page: Int
        let rect: CGRect
    }

    /// The formula whose paper is open, for as long as it is open and wherever
    /// it is now. Otherwise what was gone to last, for a moment.
    var framed: Spot? {
        guard let open = openDerivation else { return asked.map { Spot(page: $0.piece.page, rect: $0.piece.rect) } ?? openWriting.last ?? pointed }
        if let map { return map.shownDerivation(open.id).map { Spot(page: $0.page, rect: $0.rect) } }
        return Spot(page: open.page, rect: open.rect)
    }

    private func point(at spot: Spot?) {
        pointing?.cancel()
        pointed = spot
        guard spot != nil else { return }
        pointing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            // What someone looks for keeps its frame until they are done.
            guard !Task.isCancelled, let self, found == nil else { return }
            pointed = nil
        }
    }

    func stopPointing() { point(at: nil) }

    // MARK: Read, write, test

    /// The bar for a test of a map is there instead of the pens.
    /// There is never more than one of them.
    var hasMapBar: Bool { map.map { $0.hasBar && $0.naming == nil } == true && !isLooping && openDerivation == nil }

    var hasPens: Bool {
        guard tools.isInUse, typing == nil else { return false }
        // The keyboard needs the room.
        guard asked?.isTyping != true else { return false }
        guard let map, openDerivation == nil else { return true }
        return !map.hasBar && map.naming == nil && (map.style == .map || mode == .test)
    }

    /// With a loop around them.
    func pickBoxes() {
        map?.stopChoosing()
        map?.picksBoxes = true
        isLooping = true
    }

    /// The document is closed. Typed words that someone only looked at in their
    /// own writing are type again.
    func putAway() {
        preview.hide()
        liveType?.leave(isClosing: true)
        map?.pen.putAway()
    }

    func setMode(_ new: DocumentMode) {
        guard new != mode else { return }
        LastSteps.note("mode \(new)")
        preview.hide()
        if mode == .write {
            map?.pen.finish()
            liveType?.leave()
        }
        mode = new
        isLooping = false
        endTyping()
        stopChoosing()
        // Every test starts with everything hidden.
        liftedCovers = []
        if new == .test { found = nil }
        // Someone who only reads keeps the list, or the branch they look at.
        if new == .test || map?.test != nil { map?.setTest(new == .test ? MapTest(of: index.map) : nil) } else { map?.stopChoosing() }
        map?.isRead = new == .read
        second?.setMode(modeOfSecond)
        updateTools()
    }

    private func updateTools() {
        pauseTools(false)
    }

    // MARK: Pieces

    /// - Parameter loop: on the screen.
    func looped(_ new: Piece, at loop: CGRect) {
        if let map, map.picksBoxes {
            stopLooping()
            return map.choose(in: new.rect)
        }
        let goal = loopGoal
        guard goal != .cover else {
            stopLooping()
            return cover(new)
        }
        let words = wholeWords(in: new.rect, on: new.page, hasWriting: !writing(in: new).isEmpty)
        let piece = new.text.isEmpty ? Piece(page: new.page, rect: words) : new
        switch goal {
        case .answer: answer(with: piece)
        case .question:
            stopLooping()
            wish = .question(piece)
        case .ask, .cover: ask(about: piece, at: loop)
        }
    }

    /// Two loops make a card: first the question, then its answer.
    func loopQuestion() {
        loopers.forEach { $0.isLooping = true }
        loopers.forEach { $0.loopGoal = .question }
    }

    /// The circled answer goes on its card, which comes up again.
    private func answer(with piece: Piece) {
        // Not lazy: that asks twice, and a card is taken only once.
        let maker = loopers.compactMap { $0.takeCard() }.first
        stopLooping()
        guard let maker else { return }
        Task {
            await maker.answer(with: picture(page: piece.page, rect: piece.rect))
            wish = .goOn(maker)
        }
    }

    /// The answer can be on another page, or in the file beside this one.
    func loopAnswer(for maker: CardMakerModel) {
        loopers.forEach { $0.isLooping = true }
        loopers.forEach { $0.loopGoal = .answer }
        cardInWaiting = maker
    }

    /// The answer can also be in a file that is opened only now.
    func joinLoop(_ new: DocumentModel) {
        guard isLooping else { return }
        new.isLooping = true
        new.loopGoal = loopGoal
    }

    /// A card that waits in a file that is closed goes on waiting in this one.
    func keepLoop(of old: DocumentModel) {
        if let maker = old.takeCard() { cardInWaiting = maker }
    }

    private func takeCard() -> CardMakerModel? {
        defer { cardInWaiting = nil }
        return cardInWaiting
    }

    /// Nothing was circled. What was made so far is not lost.
    private func bringBackCard() {
        guard let maker = takeCard() else { return }
        Task {
            // Its sheet can still be on the way out.
            try? await Task.sleep(for: .milliseconds(400))
            wish = .goOn(maker)
        }
    }

    /// Opens the window with the questions. One is enough, on either of two
    /// files.
    func ask(about new: Piece, at loop: CGRect) {
        stopLooping()
        piece = nil
        (host ?? second)?.asked = nil
        // The name of the folder says what it is about.
        asked = AskModel(piece: new, topic: subject, loop: loop) { [weak self] in await self?.picture(page: new.page, rect: new.rect) }
    }

    /// Someone goes on without a question.
    func leaveAsked() {
        for file in [self, host, second] { if let file, file.asked?.isUnused == true { file.asked = nil } }
    }

    /// The AI pen is taken: the next loop asks, on any of the files that wait
    /// for one. A loop around boxes is not the one that asks.
    var isAsking: Bool {
        get { isLooping && loopGoal == .ask && map?.picksBoxes != true }
        set {
            // Whoever looks for the answer of a card goes back to the card.
            let isOn = newValue && loopGoal != .answer
            stopLooping()
            if isOn { loopers.forEach { $0.isLooping = true } }
        }
    }

    func loopToCover() {
        isLooping = true
        loopGoal = .cover
    }

    /// Its menu opens.
    func take(_ new: Piece) {
        stopLooping()
        piece = new
    }

    /// One loop is enough, on either of two files.
    func stopLooping() { loopers.forEach { $0.isLooping = false } }

    /// With the first one in front.
    private var loopers: [DocumentModel] { loopsWith?() ?? (host.map { [$0, self] } ?? [self, second].compactMap(\.self)) }

    /// Of files that wait for one loop, one says it for all. A question is
    /// mostly on the last one, beside its solution.
    var saysLoop: Bool {
        guard isLooping, !isAloneInFront else { return isLooping }
        let waiting = loopers.filter(\.isLooping)
        return (loopGoal == .question ? waiting.last : waiting.first) === self
    }

    func writeBeside(_ piece: Piece) {
        self.piece = nil
        addDerivation(page: piece.page, rect: piece.rect)
    }

    /// A piece of a page as it looks now, with the ink on it.
    func picture(page: Int, rect: CGRect) async -> UIImage? {
        guard layout.slides.indices.contains(page) else { return nil }
        let area = rect.insetBy(dx: -8, dy: -8).intersection(layout.paper(of: page))
        guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
        return await renderer.image(of: fullLook(of: page), region: area, pixels: min(area.width * 2, 2000), ink: inkData(of: page))
    }

    func thumbnail(of page: Int, pixels: CGFloat) async -> UIImage? {
        guard layout.slides.indices.contains(page) else { return nil }
        var look = fullLook(of: page)
        look.colour = colour
        return await thumbnail(look, paper: layout.paper(of: page), ink: inkData(of: page), pixels: pixels)
    }

    func thumbnail(of deleted: DeletedPage, pixels: CGFloat) async -> UIImage? {
        var look = deleted.page.look(in: folder.url).with(deleted.items, in: folder.url)
        look.colour = colour
        return await thumbnail(look, paper: CGRect(origin: .zero, size: look.size), ink: data(for: .sheet(deleted.id)), pixels: pixels)
    }

    /// `pixels` wide, with the ink. Of a long page the beginning.
    private func thumbnail(_ look: PageLook, paper: CGRect, ink: Data?, pixels: CGFloat) async -> UIImage? {
        let region = CGRect(x: paper.minX, y: 0, width: paper.width, height: min(look.size.height, NotebookPage.sheetHeight))
        return await renderer.image(of: look, region: region, pixels: pixels, ink: ink)
    }

    func inkData(of page: Int) -> Data? { data(for: key(of: page)) }

    /// `nil` when nothing is written.
    func data(for key: InkKey) -> Data? {
        let drawing = drawing(for: key)
        return drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
    }

    // MARK: Covers

    func cover(_ piece: Piece) {
        self.piece = nil
        changeIndex { $0.covers.append(Cover(id: UUID(), page: piece.page, rect: piece.rect)) }
    }

    func toggle(_ cover: Cover) {
        if liftedCovers.remove(cover.id) == nil { liftedCovers.insert(cover.id) }
    }

    func hideAllAgain() { liftedCovers = [] }

    func delete(_ cover: Cover) {
        liftedCovers.remove(cover.id)
        changeIndex { $0.covers.removeAll { $0.id == cover.id } }
    }

    // MARK: Extra paper

    private static let spaceStep: CGFloat = 400
    /// Nobody pulls further at once.
    private static let longest: CGFloat = 8000

    /// A page of paper becomes longer itself, a printed one gets paper below it.
    private func isPaper(_ page: Int) -> Bool {
        if case .paper = look(of: page).base { true } else { false }
    }

    func addSpace(below page: Int, atLeast needed: CGFloat = 1) {
        guard layout.pages.indices.contains(page) else { return }
        let isPaper = isPaper(page), more = (needed / Self.spaceStep).rounded(.up) * Self.spaceStep
        changePages {
            if isPaper {
                $0.change(sheet: page) { $0.height += more }
            } else {
                $0.space[page, default: 0] += more
            }
        }
    }

    var side: SidePaper { index.side ?? SidePaper() }

    /// Paper beside all pages. It never becomes narrower than what is written
    /// there.
    /// - Returns: the page that needs more than was wished for.
    @discardableResult
    func setSide(_ wished: SidePaper) async -> Int? {
        guard !isNotebook else { return nil }
        let old = side
        var new = wished, keeper: Int?
        if wished.left < old.left || wished.right < old.right {
            let need = await sideNeed()
            for edge in SidePaper.Side.allCases where wished[edge] < old[edge] && wished[edge] < need.least(edge) {
                new[edge] = need.least(edge)
                keeper = need.pages[edge]
            }
        }
        if new != side { changePages { $0.side = new.isEmpty ? nil : new } }
        return keeper
    }

    /// Everything beside the slides, also on the hidden ones.
    func sideNeed() async -> SideNeed {
        var need = SideNeed(), closed: [Int: InkKey] = [:]
        for item in index.items { need.add(item.shownRect, on: item.page) }
        for cover in index.covers { need.add(cover.rect, on: cover.page) }
        for derivation in index.derivations { need.add(derivation.rect, on: derivation.page) }
        for page in allPages {
            let key = self.key(of: page)
            if let drawing = ink[key] {
                if !drawing.strokes.isEmpty { need.add(drawing.bounds, on: page) }
            } else {
                closed[page] = key
            }
        }
        return await Self.sideNeed(need, with: closed, in: folder)
    }

    /// Also of the pages that nobody opened since the document came.
    @concurrent
    private static func sideNeed(_ known: SideNeed, with closed: [Int: InkKey], in folder: WritingFolder) async -> SideNeed {
        closed.reduce(into: known) { need, one in
            guard let data = folder.ink(one.value), let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return }
            need.add(drawing.bounds, on: one.key)
        }
    }

    // MARK: Hidden pages

    /// As someone reads them, with the hidden ones.
    var allPages: [Int] { Self.allPages(of: index, printed: printedCount) }

    private static func allPages(of index: WritingIndex, printed: Int) -> [Int] {
        (index.notebook == nil ? index.own?.order(with: printed) : nil) ?? Array(0..<printed)
    }

    func isHidden(_ page: Int) -> Bool { index.hidden.contains(page) }

    /// A page of the file itself can't be deleted: the file stays as it is. One
    /// page is always there.
    func canHide(_ pages: Set<Int>) -> Bool {
        !isNotebook && !isLocked && !pages.isEmpty && pages.allSatisfy { index.sheet(of: $0) == nil }
            && layout.order.contains { !pages.contains($0) }
    }

    func setHidden(_ pages: Set<Int>, _ isHidden: Bool) {
        changePages { if isHidden { $0.hidden.formUnion(pages) } else { $0.hidden.subtract(pages) } }
        if keepsPlace, index.lastPage != currentPage { changeIndex { $0.lastPage = currentPage } }
    }

    /// It is longer than a slide or a sheet, so its lower end can be pulled.
    func isStretched(_ page: Int) -> Bool {
        if index.space[page] != nil { return true }
        guard !isBoard, let sheet = index.sheet(of: page) else { return false }
        return sheet.print == nil && sheet.height > NotebookPage.sheetHeight + 1
    }

    /// From the menu. What is written stays, so it may stay longer.
    func setStretched(_ page: Int, _ isLonger: Bool) {
        if isLonger { addSpace(below: page) } else { setHeight(of: page, to: 0) }
    }

    /// How long a page would be if its lower end was pulled there: with room
    /// for everything on it, and either not longer at all or enough to write.
    func height(of page: Int, near wished: CGFloat) -> CGFloat {
        guard layout.pages.indices.contains(page) else { return 0 }
        let end = lastContent(on: page), plain = isPaper(page) ? NotebookPage.sheetHeight : layout.slides[page].height
        let new = max(wished, end > plain ? end + 60 : plain).rounded()
        return new - plain < 60 ? plain : min(new, plain + Self.longest)
    }

    func setHeight(of page: Int, to wished: CGFloat) {
        guard !isBoard, layout.pages.indices.contains(page) else { return }
        let new = height(of: page, near: wished), isPaper = isPaper(page), slide = layout.slides[page].height
        guard (new - layout.pages[page].height).magnitude > 1 else { return }
        changePages {
            if isPaper {
                $0.change(sheet: page) { $0.height = new }
            } else {
                $0.space[page] = new > slide ? new - slide : nil
            }
        }
    }

    /// The lower end of what is written or lies on a page.
    func lastContent(on page: Int) -> CGFloat {
        let drawing = drawing(for: key(of: page))
        let items = index.items.filter { $0.page == page }.map(\.shownRect.maxY)
        return max(drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY, items.max() ?? 0)
    }

    /// A page that is longer than a sheet, or has paper below it, grows before
    /// the writing reaches its end. A notebook gets its next page instead.
    func contentChanged(on page: Int) {
        if isBoard { return growBoard() }
        guard layout.pages.indices.contains(page) else { return }
        let end = lastContent(on: page), height = layout.pages[page].height
        guard end > 0 else { return }
        let isLong = isPaper(page) ? height > NotebookPage.sheetHeight : index.space[page] != nil
        if isLong {
            if end > height - 140 { addSpace(below: page) }
        } else if let notebook = index.notebook, notebook.growsByItself, page == notebook.pages.count - 1,
                  end > height * 0.6 {
            let next = NotebookPage(paper: notebook.paper)
            changePages { $0.insert([next], at: page + 1) }
        }
    }

    // MARK: Derivations

    func addDerivation(page: Int, rect: CGRect) {
        isLooping = false
        let derivation = Derivation(id: UUID(), title: "", page: page, rect: rect, created: .now, kind: SidePageKind.next().id)
        changeIndex { $0.derivations.append(derivation) }
        open(derivation)
    }

    func open(_ derivation: Derivation) {
        isLooping = false
        openDerivation = derivation
        updateTools()
        noteWhetherWritten(.derivation(derivation.id))
        show(page: derivation.page, rect: derivation.rect)
    }

    /// One without a word or a name was only a try, and leaves nothing behind.
    func closeDerivation() {
        guard let open = openDerivation else { return }
        if isInBox(open) {
            map?.setLength(ofDerivation: open.id, drawing(for: .derivation(open.id)).bounds.size)
        } else if open.title.isEmpty, !writtenDerivations.contains(open.id) {
            return delete(open)
        }
        openDerivation = nil
        stopPointing()
        updateTools()
        save()
    }

    /// It belongs to a box of the map and not to a place on the paper.
    func isInBox(_ derivation: Derivation) -> Bool { index.map?.derivation(derivation.id) != nil }

    func rename(_ derivation: Derivation, to title: String) {
        if isInBox(derivation) {
            map?.renameDerivation(derivation.id, to: title.trimmingCharacters(in: .whitespacesAndNewlines))
            return
        }
        guard let place = index.derivations.firstIndex(where: { $0.id == derivation.id }) else { return }
        changeIndex { $0.derivations[place].title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if openDerivation?.id == derivation.id { openDerivation = index.derivations[place] }
    }

    func setKind(_ kind: String, of derivation: Derivation) {
        SidePageKind.used(kind)
        if isInBox(derivation) {
            map?.setKind(kind, ofDerivation: derivation.id)
        } else if let place = index.derivations.firstIndex(where: { $0.id == derivation.id }) {
            changeIndex { $0.derivations[place].kind = kind }
        }
        if openDerivation?.id == derivation.id { openDerivation = index.derivations.first { $0.id == derivation.id } ?? map?.shownDerivation(derivation.id) }
    }

    func delete(_ derivation: Derivation) {
        if openDerivation?.id == derivation.id {
            openDerivation = nil
            updateTools()
        }
        stopPointing()
        if isInBox(derivation) { return map?.takeOffDerivation(derivation.id) ?? () }
        changeIndex { $0.derivations.removeAll { $0.id == derivation.id } }
        folder.save(nil, of: derivation.id)
        record(PKDrawing(), for: .derivation(derivation.id))
        save()
    }

    func title(of derivation: Derivation) -> String {
        derivation.title.isEmpty ? SidePageKind.of(derivation.kind).name : derivation.title
    }
}
