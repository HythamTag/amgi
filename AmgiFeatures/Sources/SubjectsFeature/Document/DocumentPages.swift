//
//  DocumentPages.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UIKit

/// The pages of a document or notebook, one below the other.
struct DocumentPages: UIViewRepresentable {
    struct Content: Equatable {
        var layout: PaperLayout
        var index: WritingIndex
        var openDerivation: UUID?
        var isLooping: Bool
        var mode: DocumentMode
        var liftedCovers: Set<UUID>
        var chosenItem: UUID?
        var picked: Picked?
        var hasLasso = false
        var typing: TypingState?
        var target: PageTarget?
        /// What has a frame around it.
        var framed: DocumentModel.Spot?
        /// Below an equation that is not type yet.
        var preview: PreviewLook?
        /// Printed words, while their menu is open.
        var selected: Piece?
        var map: MapShown?
        /// Which names of boxes are known, `nil` without any.
        var words: Int?
        var paperIsOnTop = false
        var allowsFinger: Bool
        /// Of printed pages.
        var colour = PrintColour.white
        var accent: Color

        /// Where a board or document is scrolled to comes from the screen itself.
        /// If it counted as a change, scrolling across pages would re-apply all
        /// page overlays and guides on every page boundary.
        fileprivate var withoutPlace: Content {
            var new = self
            new.index.boardView = nil
            new.index.lastPage = 0
            return new
        }

        fileprivate var added: CGSize { index.notebook?.pages.first?.added ?? .zero }
    }

    struct PreviewLook: Equatable {
        var shown: WritingPreview.Shown
        var open: WritingPreview.Sign?
    }

    let model: DocumentModel
    let content: Content
    /// The piece and its frame in this view.
    let onPiece: (_ piece: Piece, _ frame: CGRect) -> Void
    var onWord: (_ word: WordLink, _ frame: CGRect) -> Void = { _, _ in }

    func makeUIView(context: Context) -> DocumentPagesView {
        let view = DocumentPagesView(model: model, content: content)
        view.onPiece = onPiece
        view.onWord = onWord
        return view
    }

    func updateUIView(_ view: DocumentPagesView, context: Context) {
        view.onPiece = onPiece
        view.onWord = onWord
        view.show(content)
    }
}

final class DocumentPagesView: UIView, UIScrollViewDelegate {
    static let maximumZoom: CGFloat = 5

    let scrollView = UIScrollView()
    var onPiece: ((_ piece: Piece, _ frame: CGRect) -> Void)?
    var onWord: ((_ word: WordLink, _ frame: CGRect) -> Void)?
    private let model: DocumentModel
    private let paper = UIView()
    private let formulaPicker = FormulaPickerView()
    private lazy var grips = PaperGrips(on: self, hands: Self.hands)
    private var content: DocumentPages.Content
    /// What the pages on screen show. Behind `content` while someone writes.
    private var layout: PaperLayout
    private(set) var pages: [Int: PageView] = [:]
    private var zoom: CGFloat = 1
    private var laidOutWidth: CGFloat = 0
    private var shownTarget: PageTarget?
    private var isSettling = false
    private var shownBox: Set<UUID> = []
    /// While someone pulls an edge of the paper beside the slides.
    private var need: SideNeed?
    /// Paper that came to the left and above on a map.
    private var added: CGSize

    /// Points on screen for one point on paper, without a pinch in progress.
    private var scale: CGFloat { max(bounds.width, 1) / PaperLayout.screenWidth * zoom }

    /// All the paper is never narrower than the screen, and a board never
    /// smaller.
    private var minimumZoom: CGFloat {
        guard layout.isBoard, bounds.width > 0 else { return layout.zoomOfWidth }
        let whole = max(bounds.width / layout.size.width, bounds.height / layout.size.height)
        return max(whole * PaperLayout.screenWidth / bounds.width, BoardView.smallest)
    }

    private var isWriting: Bool { pages.values.contains { $0.isWriting } }

    init(model: DocumentModel, content: DocumentPages.Content) {
        self.model = model
        self.content = content.withoutPlace
        layout = content.layout
        added = content.added
        zoom = content.layout.isBoard ? 1 : content.layout.zoomOfWidth
        super.init(frame: .zero)
        clipsToBounds = true
        scrollView.delegate = self
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.contentInset.bottom = WritingTools.barHeight
        scrollView.alwaysBounceVertical = true
        scrollView.accessibilityIdentifier = "subjects.document"
        scrollView.pinchGestureRecognizer?.allowedTouchTypes = Self.hands
        scrollView.addSubview(paper)
        addSubview(scrollView)
        addGestureRecognizer(HandCare(for: scrollView))
        formulaPicker.isHidden = true
        formulaPicker.onPick = { [weak self] in self?.picked($0) }
        addSubview(formulaPicker)
        grips.isWriting = { [weak self] in self?.isWriting ?? true }
        grips.onBegin = { [weak self] in self?.askForNeed(at: $0) }
        grips.ghost = { [weak self] in self?.ghost(of: $0, at: $1) }
        grips.onEnd = { [weak self] in self?.pulled($0, to: $1) }
        grips.onCancel = { [weak self] in self?.showGrips() }
        grips.onStep = { [weak self] in self?.stepped($0, isMore: $1) }
        model.middle = { [weak self] in self?.middle }
        model.place = { [weak self] in self?.place(of: $0) ?? .zero }
        model.history = { [weak self] in self?.history(of: $0) }
        model.steps = { [weak self] key in self?.pages.values.first { $0.key == key }?.canvas.undoManager }
        model.showInk = { [weak self] key, ink in self?.pages.values.first { $0.key == key }?.show(ink: ink) }
        model.melt = { [weak self] key, ink in self?.pages.values.first { $0.key == key }?.melt(ink) }
        model.zoomBoard = { [weak self] in self?.zoomBoard($0) }
        model.tools.takeTaps(on: self) { [weak model] in
            guard let model else { return false }
            return model.mode == .write && model.typing == nil && model.map?.isFixed != true
        }
        apply(content)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Three fingers mean the same with and without a keyboard.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    private static let hands = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) }
    private static let handsAndPencil = hands + [NSNumber(value: UITouch.TouchType.pencil.rawValue)]

    // MARK: Changes from the model

    func show(_ new: DocumentPages.Content) {
        let new = new.withoutPlace
        guard new != content else { return }
        // The small preview comes and goes while someone writes, and moves
        // nothing else.
        content.preview = new.preview
        guard new != content else {
            for page in pages.values { page.show(preview: new.preview, accent: tintColor) }
            return
        }
        content = new
        apply(new)
    }

    private func apply(_ content: DocumentPages.Content) {
        // While someone writes, the pencil never scrolls. Otherwise it may.
        let isWritable = content.mode == .write
        scrollView.panGestureRecognizer.allowedTouchTypes = isWritable ? Self.hands : Self.handsAndPencil
        scrollView.panGestureRecognizer.minimumNumberOfTouches = isWritable && content.allowsFinger ? 2 : 1
        formulaPicker.isHidden = !content.isLooping
        tintColor = UIColor(content.accent)
        grips.colour(tintColor)
        updateLayout()
        for page in pages.values { showMarks(on: page) }
        goToTarget()
        showChosenBox()
        makeRoomForTyping()
        showGrips()
        if content.openDerivation == nil, content.typing == nil, !content.paperIsOnTop { returnPalette() }
    }

    // MARK: Items

    /// What is in the middle of the screen: new things go there.
    private var middle: PageSpot? {
        guard laidOutWidth > 0, !layout.pages.isEmpty else { return nil }
        let now = scale * scrollView.zoomScale
        let center = CGPoint(
            x: (scrollView.contentOffset.x + bounds.width / 2) / now, y: (scrollView.contentOffset.y + bounds.height * 0.42) / now
        )
        let number = layout.page(at: center.y), page = layout.pages[number]
        return PageSpot(page: number, point: CGPoint(x: center.x - page.minX, y: min(max(center.y - page.minY, 0), page.height)))
    }

    /// Of the page with this ink. The undo button follows to that page.
    private func history(of key: InkKey) -> UndoManager? {
        guard let page = pages.values.first(where: { $0.key == key }) else { return nil }
        model.tools.activate(page.canvas)
        return page.canvas.undoManager
    }

    /// The keyboard covers the lower half. The line that someone types in goes
    /// up.
    private func makeRoomForTyping() {
        let naming = content.map?.naming, isTyping = content.typing != nil || naming != nil
        if layout.isBoard, laidOutWidth > 0, zoom < 0.7, let item = model.item(content.typing?.item) {
            show(BoardView(center: CGPoint(x: item.rect.midX, y: item.rect.midY), zoom: 1))
            noteBoardView()
        }
        if let rect = naming.flatMap({ content.map?.plan.rects[$0.box] }), laidOutWidth > 0, zoom < 0.45 {
            show(BoardView(center: CGPoint(x: rect.midX, y: rect.midY), zoom: 0.7))
            noteBoardView()
        }
        let room = isTyping ? max(bounds.height * 0.6, WritingTools.barHeight) : WritingTools.barHeight
        if scrollView.contentInset.bottom != room { scrollView.contentInset.bottom = room }
        guard let page = pages.values.first(where: { $0.typingFrame != nil }), let frame = page.typingFrame else { return }
        let line = convert(frame, from: page), top: CGFloat = 60, end = bounds.height * 0.42
        let move = line.minY < top ? line.minY - top : max(line.maxY - end, 0)
        // On a map the next box can also be beside the screen.
        let aside = naming == nil ? 0 : line.minX < top ? line.minX - top : max(line.maxX - bounds.width + top, 0)
        guard move != 0 || aside != 0 else { return }
        let offset = scrollView.contentOffset
        scrollView.setContentOffset(allowed(CGPoint(x: offset.x + aside, y: offset.y + move)), animated: true)
    }

    /// The arrow keys can lead to a box out of sight.
    private func showChosenBox() {
        guard let map = content.map, map.naming == nil, map.chosen.count == 1, map.chosen != shownBox else { return }
        shownBox = map.chosen
        guard let rect = map.chosen.first.flatMap({ map.plan.rects[$0] }), laidOutWidth > 0, scrollView.zoomScale == 1 else { return }
        let middle = CGPoint(x: rect.midX * scale, y: rect.midY * scale), offset = scrollView.contentOffset
        guard !CGRect(origin: offset, size: bounds.size).insetBy(dx: 30, dy: 90).contains(middle) else { return }
        scrollView.setContentOffset(allowed(CGPoint(x: middle.x - bounds.width / 2, y: middle.y - bounds.height / 2)), animated: true)
    }

    /// Under a box that someone drags to the edge of the screen. Returns how
    /// far it went.
    private func scrollMap(_ by: CGPoint) -> CGPoint {
        let old = scrollView.contentOffset
        scrollView.contentOffset = allowed(CGPoint(x: old.x + by.x, y: old.y + by.y))
        return CGPoint(x: scrollView.contentOffset.x - old.x, y: scrollView.contentOffset.y - old.y)
    }

    /// New paper waits until the pencil is up. A page of a notebook that came
    /// to another place gets a new view there, and a hidden one has none.
    private func updateLayout() {
        guard !isWriting else { return }
        let moved = pages.filter { !content.layout.pages.indices.contains($0) || model.key(of: $0) != $1.key || content.index.hidden.contains($0) }
        for (number, page) in moved {
            page.stopLoading()
            page.leaveQuietly()
            pages[number] = nil
        }
        for page in pages.values { page.show(model.look(of: page.number)) }
        let move = CGSize(width: content.added.width - added.width, height: content.added.height - added.height)
        guard layout != content.layout || !moved.isEmpty || move != .zero else { return }
        var top = topOnPaper.moved(move)
        // With more paper beside the slides, all of it is on the screen again
        // for someone who saw all of it. Everyone else stays where they are.
        let sawAll = zoom <= minimumZoom * 1.001, isSheet = !layout.isBoard && !content.layout.isBoard
        top.x += content.layout.side.left - layout.side.left
        layout = content.layout
        added = content.added
        if isSheet { zoom = sawAll ? minimumZoom : max(zoom, minimumZoom) }
        if laidOutWidth > 0 { settle(at: top) }
    }

    private func showMarks(on page: PageView) {
        let marks = content.index.sortedDerivations
            .filter { $0.page == page.number }
            .enumerated()
            .map { (derivation: $1, number: $0 + 1) }
        page.show(marks: marks, open: content.openDerivation, accent: tintColor)
        page.show(
            covers: content.index.covers.filter { $0.page == page.number },
            lifted: content.liftedCovers, isTest: content.mode == .test, accent: tintColor
        )
        page.show(
            items: content.index.items.filter { $0.page == page.number }, chosen: content.chosenItem,
            typing: content.typing, accent: tintColor
        )
        page.show(words: content.words == nil ? [] : model.words.links(on: page.number, of: model))
        page.show(selected: content.selected?.page == page.number ? content.selected?.lines ?? [] : [])
        if let map = content.map { page.show(map: map) }
        page.show(picked: content.picked, accent: tintColor)
        page.show(lasso: content.hasLasso)
        page.showWritingGuides()
        page.canvas.isUserInteractionEnabled = content.mode == .write && !content.hasLasso
        page.show(preview: content.preview, accent: tintColor)
        page.highlight(content.framed?.page == page.number ? content.framed?.rect : nil)
    }

    private func goToTarget() {
        guard let target = content.target, target != shownTarget, laidOutWidth > 0,
              layout.pages.indices.contains(target.page) else { return }
        shownTarget = target
        if layout.isBoard {
            guard let rect = target.rect else { return }
            show(BoardView.around(rect, screen: bounds.size, zoom: max(zoom, 0.7)))
            noteBoardView()
            for page in pages.values { showMarks(on: page) }
            return
        }
        let page = layout.pages[target.page]
        var top = page.minY - PaperLayout.gap
        var left = page.minX - PaperLayout.gap
        if let rect = target.rect {
            let screen = CGSize(width: bounds.width / scale, height: bounds.height / scale)
            // The whole slide if it fits, or else the formula in the upper part.
            if rect.maxY > screen.height * 0.8 { top = page.minY + rect.minY - screen.height * 0.3 }
            left = page.minX + rect.midX - screen.width / 2
        }
        scrollView.contentOffset = allowed(CGPoint(x: left * scale, y: top * scale))
        updatePages()
        for page in pages.values { showMarks(on: page) }
    }

    /// The paper beside the page made it narrower. The formula that it is
    /// about stays in sight.
    private func keepFormulaInSight() {
        guard content.openDerivation != nil, !layout.isBoard, let framed = content.framed, layout.pages.indices.contains(framed.page) else { return }
        let page = layout.pages[framed.page].origin
        let frame = framed.rect.offsetBy(dx: page.x, dy: page.y).applying(CGAffineTransform(scaleX: scale, y: scale))
        let seen = CGRect(origin: scrollView.contentOffset, size: bounds.size)
        guard !seen.contains(frame) else { return }
        scrollView.contentOffset = allowed(CGPoint(x: frame.midX - bounds.width / 2, y: frame.midY - bounds.height * 0.35))
        updatePages()
    }

    /// Another sheet of paper had the palette and is gone.
    private func returnPalette() {
        guard window != nil, !content.paperIsOnTop, let page = pages[model.currentPage] else { return }
        if !pages.values.contains(where: { model.tools.isActive($0.canvas) }) { model.tools.activate(page.canvas) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        returnPalette()
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = topOnPaper, board = shownBoard ?? model.boardView
        scrollView.frame = bounds
        formulaPicker.frame = bounds
        guard bounds.width > 0 else { return }
        if bounds.width != laidOutWidth {
            let isNarrower = laidOutWidth > bounds.width
            if layout.isBoard { show(board) } else { settle(at: laidOutWidth > 0 ? top : .zero) }
            laidOutWidth = bounds.width
            goToTarget()
            if isNarrower { keepFormulaInSight() }
            returnPalette()
        } else {
            updatePages()
        }
    }

    /// What is at the top left corner of the screen.
    private var topOnPaper: CGPoint {
        guard laidOutWidth > 0 else { return .zero }
        let scale = laidOutWidth / PaperLayout.screenWidth * zoom
        return CGPoint(x: scrollView.contentOffset.x / scale, y: scrollView.contentOffset.y / scale)
    }

    // MARK: Boards

    private var shownBoard: BoardView? {
        guard layout.isBoard, laidOutWidth > 0 else { return nil }
        let scale = laidOutWidth / PaperLayout.screenWidth * zoom
        return BoardView(center: CGPoint(x: scrollView.bounds.midX / scale, y: scrollView.bounds.midY / scale), zoom: zoom)
    }

    private func show(_ view: BoardView) {
        zoom = min(max(view.zoom, minimumZoom), BoardView.largest)
        settle(at: CGPoint(x: view.center.x - bounds.width / 2 / scale, y: view.center.y - bounds.height / 2 / scale))
    }

    /// It opens at the same place the next time.
    private func noteBoardView() {
        guard scrollView.zoomScale == 1, let view = shownBoard else { return }
        // Not while SwiftUI is still updating this view.
        Task { [model] in model.boardShows(view) }
    }

    private func zoomBoard(_ wish: BoardZoom) {
        guard layout.isBoard, laidOutWidth > 0, scrollView.zoomScale == 1 else { return }
        switch wish {
        case .to(let new):
            scrollView.setZoomScale(min(max(new, minimumZoom), BoardView.largest) / zoom, animated: true)
        case .all:
            guard let content = model.contentRect else { return }
            let view = BoardView.around(content, screen: bounds.size, zoom: 1)
            let size = CGSize(width: bounds.width * zoom / view.zoom, height: bounds.height * zoom / view.zoom)
            scrollView.zoom(to: CGRect(
                x: view.center.x * scale - size.width / 2, y: view.center.y * scale - size.height / 2, width: size.width, height: size.height
            ), animated: true)
        }
    }

    /// Lays all pages out at the present scale, with `top` in the corner.
    private func settle(at top: CGPoint) {
        isSettling = true
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 1
        scrollView.zoomScale = 1
        paper.frame = CGRect(x: 0, y: 0, width: layout.size.width * scale, height: layout.size.height * scale)
        scrollView.contentSize = paper.frame.size
        for page in pages.values { place(page) }
        scrollView.contentOffset = allowed(CGPoint(x: top.x * scale, y: top.y * scale))
        scrollView.minimumZoomScale = minimumZoom / zoom
        scrollView.maximumZoomScale = Self.maximumZoom / zoom
        isSettling = false
        updatePages()
        loadDetails()
    }

    private func allowed(_ offset: CGPoint) -> CGPoint {
        let end = CGPoint(
            x: scrollView.contentSize.width - scrollView.bounds.width,
            y: scrollView.contentSize.height + scrollView.contentInset.bottom - scrollView.bounds.height
        )
        return CGPoint(x: min(max(offset.x, 0), max(end.x, 0)), y: min(max(offset.y, 0), max(end.y, 0)))
    }

    private func place(_ page: PageView) {
        guard layout.pages.indices.contains(page.number) else { return }
        page.place(at: layout.pages[page.number].origin, paper: layout.paper(of: page.number), slide: layout.slides[page.number], scale: scale)
    }

    /// Keeps the pages on screen, those next to them, and the one that was
    /// written on last: it holds the palette and what can be undone. All the
    /// others go, since each holds a picture of its slide.
    private func updatePages() {
        guard !isSettling, bounds.width > 0, !layout.pages.isEmpty else { return }
        let now = scale * scrollView.zoomScale
        let top = scrollView.contentOffset.y / now
        let height = bounds.height / now
        let near = layout.pages(from: top - height * 0.7, to: top + height * 1.7)
        for (number, page) in pages where !near.contains(number) && !model.tools.isActive(page.canvas) {
            page.stopLoading()
            page.leaveQuietly()
            pages[number] = nil
        }
        for number in near where pages[number] == nil {
            let page = newPage(number)
            paper.addSubview(page)
            place(page)
            showMarks(on: page)
        }
        showInk()
        showGrips()
        let current = layout.page(at: top + height * 0.4)
        if current != model.currentPage {
            // Not while SwiftUI is still updating this view.
            Task { [model] in model.pageBecameCurrent(current) }
        }
    }

    // MARK: Extra paper

    /// The edges that can be pulled. The ones beside the slides only while all
    /// the paper is on the screen from side to side.
    private func showGrips() {
        guard content.mode == .write, !layout.isBoard, laidOutWidth > 0, !content.isLooping, !content.hasLasso, content.typing == nil else {
            return grips.show([:], accent: tintColor)
        }
        var places: [PaperEdge: CGPoint] = [:]
        if scrollView.zoomScale == 1, zoom <= minimumZoom * 1.001 {
            for side in SidePaper.Side.allCases where layout.side[side] > 0 {
                places[.side(side)] = CGPoint(x: layout.side.place(of: side) * bounds.width, y: bounds.height * 0.45)
            }
        }
        let now = scale * scrollView.zoomScale, offset = scrollView.contentOffset
        for number in pages.keys where layout.pages.indices.contains(number) && model.isStretched(number) {
            let page = layout.pages[number]
            places[.below(number)] = CGPoint(x: page.midX * now - offset.x, y: page.maxY * now - offset.y)
        }
        grips.show(places, accent: tintColor, fingersDraw: content.allowsFinger)
    }

    /// The height of a page whose lower end lies there on the screen.
    private func height(of page: Int, at place: CGPoint) -> CGFloat {
        (place.y + scrollView.contentOffset.y) / (scale * scrollView.zoomScale) - layout.pages[page].minY
    }

    /// What is written beside the slides is read from the files, so it comes a
    /// moment later.
    private func askForNeed(at edge: PaperEdge) {
        need = nil
        guard case .side = edge else { return }
        Task { need = await model.sideNeed() }
    }

    private func widths(_ side: SidePaper.Side, at place: CGPoint) -> (new: SidePaper, words: String) {
        var new = layout.side.pulled(side, to: place.x / bounds.width)
        if let need, need.least(side) > new[side], let page = need.pages[side] {
            new[side] = need.least(side)
            return (new, L("Page \(model.index.name(of: page)) needs this space"))
        }
        let size = Int((new[side] / SidePaper.step).rounded())
        guard size > 0 else { return (new, L("No Space")) }
        return (new, new.left == new.right ? L("Size \(size), the same on both sides") : L("Size \(size)"))
    }

    private func ghost(of edge: PaperEdge, at place: CGPoint) -> PaperGrips.Ghost? {
        switch edge {
        case .side(let side):
            guard bounds.width > 0 else { return nil }
            let (new, words) = widths(side, at: place), x = new.place(of: side) * bounds.width
            let paper = side == .left ? CGRect(x: 0, y: 0, width: x, height: bounds.height)
                : CGRect(x: x, y: 0, width: bounds.width - x, height: bounds.height)
            return PaperGrips.Ghost(line: CGRect(x: x - 1, y: 0, width: 2, height: bounds.height), paper: paper, words: words)
        case .below(let number):
            guard layout.pages.indices.contains(number) else { return nil }
            let now = scale * scrollView.zoomScale, offset = scrollView.contentOffset
            let page = layout.pages[number], paper = layout.paper(of: number)
            let left = (page.minX + paper.minX) * now - offset.x, width = paper.width * now
            let end = (page.minY + model.height(of: number, near: height(of: number, at: place))) * now - offset.y
            let slide = (page.minY + min(layout.slides[number].height, NotebookPage.sheetHeight)) * now - offset.y
            return PaperGrips.Ghost(
                line: CGRect(x: left, y: end - 1, width: width, height: 2),
                paper: CGRect(x: left, y: slide, width: width, height: max(end - slide, 0))
            )
        }
    }

    private func pulled(_ edge: PaperEdge, to place: CGPoint) {
        switch edge {
        case .side(let side):
            guard bounds.width > 0 else { return }
            let new = widths(side, at: place).new
            Task {
                await model.setSide(new)
                showGrips()
            }
        case .below(let page):
            guard layout.pages.indices.contains(page) else { return }
            model.setHeight(of: page, to: height(of: page, at: place))
            Task { showGrips() }
        }
    }

    private func stepped(_ edge: PaperEdge, isMore: Bool) {
        let step: CGFloat = isMore ? 250 : -250, small = isMore ? SidePaper.step : -SidePaper.step
        switch edge {
        case .side(let side):
            var new = layout.side
            new[side] = SidePaper.near(new[side] + small)
            Task { [model, new] in await model.setSide(new) }
        case .below(let page):
            guard layout.pages.indices.contains(page) else { return }
            model.setHeight(of: page, to: layout.pages[page].height + step)
        }
    }

    /// The canvases stay where they are during a pinch.
    private func showInk() {
        let pinch = scrollView.zoomScale
        let corner = CGPoint(x: scrollView.contentOffset.x / pinch, y: scrollView.contentOffset.y / pinch)
        for page in pages.values {
            let visible = CGRect(origin: corner, size: bounds.size)
                .offsetBy(dx: page.bounds.minX - page.frame.minX, dy: page.bounds.minY - page.frame.minY)
            if pinch == 1 || !page.showsInk { page.showInk(visible: visible) }
            guard layout.isBoard else { continue }
            let seen = CGSize(width: bounds.width / pinch, height: bounds.height / pinch)
            page.showBoard(visible: CGRect(origin: visible.origin, size: seen), pinch: pinch)
        }
    }

    private func newPage(_ number: Int) -> PageView {
        let page = PageView(number: number, model: model)
        page.onOpen = { [weak self] in self?.model.open($0) }
        page.onWritingEnd = { [weak self] in
            self?.updateLayout()
            self?.showInk()
        }
        page.onPiece = { [weak self, weak page] piece in
            if let page { self?.chose(piece, on: page) }
        }
        page.onWord = { [weak self, weak page] word in
            guard let self, let page else { return }
            onWord?(word, convert(page.onScreen(word.rect), from: page).intersection(bounds))
        }
        page.onScroll = { [weak self] in self?.scrollMap($0) ?? .zero }
        page.onOther = { [weak self, weak page] place in
            guard let self, let page, !layout.isBoard, !page.bounds.contains(place) else { return nil }
            return pages.values.first { $0 !== page && $0.bounds.contains($0.convert(place, from: page)) }
        }
        pages[number] = page
        return page
    }

    private func loadDetails() {
        for page in pages.values {
            page.loadDetail(visible: page.convert(bounds, from: self))
        }
    }

    private func picked(_ rect: CGRect) {
        let offset = scrollView.contentOffset
        var onPaper = CGRect(
            x: (rect.minX + offset.x) / scale, y: (rect.minY + offset.y) / scale,
            width: rect.width / scale, height: rect.height / scale
        )
        // A tap instead of a circle: take what is around it.
        if onPaper.width < 30 { onPaper = onPaper.insetBy(dx: -120, dy: 0) }
        if onPaper.height < 16 { onPaper = onPaper.insetBy(dx: 0, dy: -35) }
        guard let part = layout.part(in: onPaper) else { return }
        let corner = layout.pages[part.page].origin
        let frame = CGRect(
            x: (corner.x + part.rect.minX) * scale - offset.x, y: (corner.y + part.rect.minY) * scale - offset.y,
            width: part.rect.width * scale, height: part.rect.height * scale
        )
        onPiece?(Piece(page: part.page, rect: part.rect), frame.intersection(bounds))
    }

    /// Words someone selected, or a colour that was tapped.
    private func chose(_ piece: Piece, on page: PageView) {
        let frame = convert(page.onScreen(piece.rect), from: page).intersection(bounds)
        onPiece?(piece, frame.isNull ? CGRect(x: bounds.midX, y: bounds.midY, width: 1, height: 1) : frame)
    }

    /// On the screen, as far as it can be seen.
    private func place(of piece: Piece) -> CGRect {
        guard let page = pages[piece.page] else { return .zero }
        let frame = convert(page.onScreen(piece.rect), from: page).intersection(bounds)
        return frame.isNull ? .zero : convert(frame, to: nil)
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { paper }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { model.comesToFront() }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { updatePages() }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale pinch: CGFloat) {
        guard pinch != 1 else { return }
        let now = scale * pinch
        let top = CGPoint(x: scrollView.contentOffset.x / now, y: scrollView.contentOffset.y / now)
        zoom = min(max(zoom * pinch, minimumZoom), Self.maximumZoom)
        settle(at: top)
        noteBoardView()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settled() }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settled() }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settled() }

    private func settled() {
        loadDetails()
        noteBoardView()
    }
}
