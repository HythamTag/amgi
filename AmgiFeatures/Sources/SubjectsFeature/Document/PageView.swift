//
//  PageView.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import PencilKit
import Theme
import UIKit

/// One page: the slide or paper, extra paper below it, the ink and the marks
/// of its derivations.
final class PageView: UIView, PKCanvasViewDelegate {
    let number: Int
    /// Tells pages of a notebook apart when their numbers change.
    let key: InkKey
    let canvas = PaperCanvasView()
    var isWriting: Bool { model.tools.isWriting(on: canvas) }
    private(set) var showsInk = false
    /// A line that is cancelled has no end for PencilKit, but it has one here.
    private var stroke: Task<Void, Never>?
    /// What was on the paper when other ink came during a line.
    private var before: PKDrawing?
    /// Ink that is on its way out.
    private(set) var melting: Set<UIImageView> = []
    /// More would take too long to draw, and nobody would look at all of it.
    private static let largestMelt: CGFloat = 1_500_000
    var onWritingEnd: (() -> Void)?
    var onOpen: ((Derivation) -> Void)?
    /// Words that were selected, or a colour that was tapped.
    var onPiece: ((Piece) -> Void)?
    /// The name of a box was tapped.
    var onWord: ((WordLink) -> Void)?
    /// Moves the paper under the finger, and returns how far it went.
    var onScroll: ((CGPoint) -> CGPoint)?

    private let model: DocumentModel
    private let slideView = UIImageView()
    /// The visible part of the slide, when the zoom asks for more than the
    /// picture of the whole slide has.
    private let detailView = UIImageView()
    /// The pattern of a board, instead of a picture of the slide.
    private let boardPaper: BoardPaperView?
    /// The boxes of a map.
    private let mapView: MapView?
    /// All the ink of a board in low quality, for a pinch: the canvas covers
    /// little more than the screen.
    private let farInk = UIImageView()
    private var farRect = CGRect.zero
    private var farTask: Task<Void, Never>?
    private var boardVisible: CGRect?
    private let edge = UIView()
    /// Over the words that someone selects.
    private let selection = CAShapeLayer()
    private var selectionStart: CGPoint?
    private var selected: [CGRect] = []
    private let tap = StillTap()
    private static let fingers = [UITouch.TouchType.direct, .indirectPointer].map { NSNumber(value: $0.rawValue) }
    private lazy var press: UILongPressGestureRecognizer = {
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
        press.minimumPressDuration = 0.35
        press.delegate = self
        return press
    }()
    private let outline = UIView()
    private var words: [WordLinkView] = []
    private var marks: [MarkButton] = []
    private var covers: [CoverButton] = []
    private var items: [UUID: PageItemView] = [:]
    private var itemFrame: ItemFrameView?
    private var textView: ItemTextView?
    private var typedItem: UUID?
    /// The item that was just touched shows its menu at once.
    private var opensMenu = false
    private var pageSize = CGSize.zero
    private var look: PageLook
    private var slide = CGSize.zero
    private var scale: CGFloat = 0
    private var isLoading = true
    private var shown: (look: PageLook, pixels: CGFloat)?
    private var slideTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?

    init(number: Int, model: DocumentModel) {
        self.number = number
        self.model = model
        key = model.key(of: number)
        look = model.look(of: number)
        boardPaper = model.isBoard ? BoardPaperView() : nil
        mapView = model.map.map { MapView(model: model, map: $0) }
        super.init(frame: .zero)
        clipsToBounds = true
        farInk.isHidden = true
        edge.backgroundColor = .separator
        outline.isHidden = true
        outline.layer.borderWidth = 2
        outline.layer.cornerRadius = 6
        for view in [slideView, detailView, boardPaper, farInk, edge, outline].compactMap(\.self) {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        if let mapView {
            insertSubview(mapView, belowSubview: farInk)
            mapView.scroll = { [weak self] in self?.onScroll?($0) ?? .zero }
            mapView.listen(on: self, below: canvas)
        }
        canvas.isScrollEnabled = false
        canvas.accessibilityIdentifier = "subjects.page.\(number + 1)"
        canvas.accessibilityLabel = L("Page \(number + 1)")
        addSubview(canvas)
        if let mapView { addSubview(mapView.controls) }
        canvas.delegate = self
        canvas.onWish = { [weak self] in self?.fulfil($0) ?? true }
        if let pen = model.map?.pen { canvas.onTrail = { [weak pen] in pen?.trail($0) } }
        canvas.load(model.drawing(for: key))
        isLoading = false
        colourPaper()
        model.tools.attach(canvas)
        tap.addTarget(self, action: #selector(tapped))
        tap.allowedTouchTypes = Self.fingers
        tap.delegate = self
        addGestureRecognizer(tap)
        if model.canHighlight { addGestureRecognizer(press) }
        // The sharp part of a slide would hide it.
        layer.insertSublayer(selection, above: detailView.layer)
        loadFarInk()
    }

    /// Another paper below the same ink.
    func show(_ new: PageLook) {
        guard new != look else { return }
        look = new
        colourPaper()
        dropDetail()
        if scale > 0 { loadSlide() }
        loadFarInk()
    }

    private func colourPaper() {
        backgroundColor = look.tint.color
        canvas.isOnDarkPaper = look.tint.isDark
        layoutItems()
        if let boardVisible { showBoard(visible: boardVisible, pinch: 1) }
        if model.tools.isActive(canvas) { model.tools.activate(canvas) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Layout

    /// Never during a stroke: a canvas that changes its size would drop it.
    func place(in frame: CGRect, slide: CGSize, scale: CGFloat) {
        let frame = CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        guard frame != self.frame || scale != self.scale || slide != self.slide else { return }
        if scale != self.scale { dropDetail() }
        self.frame = frame
        self.slide = slide
        self.scale = scale
        pageSize = CGSize(width: frame.width / scale, height: frame.height / scale)
        slideView.frame = CGRect(x: 0, y: 0, width: slide.width * scale, height: slide.height * scale)
        edge.frame = CGRect(x: 0, y: slideView.frame.maxY, width: bounds.width, height: 1)
        edge.isHidden = bounds.height <= slideView.frame.maxY + 1
        // The zoom of a canvas without a size would be lost.
        if canvas.frame.isEmpty {
            canvas.frame = CGRect(x: 0, y: 0, width: min(bounds.width, 100), height: min(bounds.height, 100))
        }
        canvas.setPaper(size: CGSize(width: frame.width / scale, height: frame.height / scale), scale: scale)
        mapView?.place(scale: scale)
        layoutMarks()
        layoutCovers()
        layoutItems()
        layoutWords()
        farInk.frame = onScreen(farRect)
        show(selected: selected)
        loadSlide()
    }

    /// Ink that did not come from the pen. New paper under a line that is being
    /// drawn would end it, so it waits for the end of the line.
    func show(ink: PKDrawing) {
        if isWriting { before = canvas.drawing } else { canvas.drawing = ink }
    }

    /// Ink that became type fades while the type comes, below the pen: a
    /// change in one step would look like something got lost.
    func melt(_ ink: PKDrawing) {
        let rect = ink.bounds.insetBy(dx: -4, dy: -4), shown = onScreen(rect)
        guard window != nil, !ink.strokes.isEmpty, shown.width * shown.height < Self.largestMelt else { return }
        let view = UIImageView(image: ink.picture(of: rect, scale: scale * max(traitCollection.displayScale, 1), isDark: look.tint.isDark))
        view.frame = shown
        view.isUserInteractionEnabled = false
        insertSubview(view, belowSubview: canvas)
        melting.insert(view)
        UIView.animate(withDuration: 0.35, delay: 0, options: .allowUserInteraction) {
            view.alpha = 0
        } completion: { [weak self] _ in
            view.removeFromSuperview()
            self?.melting.remove(view)
        }
    }

    /// The new ink together with the line that was drawn meanwhile.
    private func showLateInk() {
        guard let before else { return }
        self.before = nil
        let old = Set(before.strokes.map(\.path.creationDate))
        canvas.drawing = PKDrawing(strokes: model.drawing(for: key).strokes + canvas.drawing.strokes.filter { !old.contains($0.path.creationDate) })
    }

    /// `visible` is the screen in the coordinates of this page.
    func showInk(visible: CGRect) {
        guard !isWriting else { return }
        canvas.cover(visible: visible)
        showsInk = true
    }

    // MARK: Boards

    /// `visible` as in `showInk`, also during a pinch: then `pinch` is not 1.
    func showBoard(visible: CGRect, pinch: CGFloat) {
        guard let boardPaper, case .paper(let paper) = look.base, scale > 0 else { return }
        boardVisible = visible
        boardPaper.show(paper, scale: scale, pinch: pinch, visible: visible)
        mapView?.show(visible: visible)
        for (id, view) in items { view.isHidden = id == typedItem || isFar(view) }
        farInk.isHidden = pinch > 0.95
    }

    /// What is far out of sight is not drawn.
    private func isFar(_ view: UIView) -> Bool {
        guard let boardVisible else { return false }
        return !boardVisible.insetBy(dx: -boardVisible.width / 2, dy: -boardVisible.height / 2).intersects(view.frame)
    }

    /// From the disk, a moment after the writing was saved there.
    private func loadFarInk(after seconds: Double = 0) {
        guard boardPaper != nil else { return }
        farTask?.cancel()
        farTask = Task { [weak self, renderer = model.renderer, folder = model.folder, key] in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled else { return }
            let far = await renderer.ink(key, in: folder, isDark: self?.look.tint.isDark == true)
            guard !Task.isCancelled, let self else { return }
            farInk.image = far?.picture
            farRect = far?.rect ?? .zero
            farInk.frame = onScreen(farRect)
        }
    }

    /// The scale of the screen is known only now.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { loadSlide() }
    }

    // MARK: Pictures

    /// About 32 MB for one page.
    private static let maximumPixels: CGFloat = 8_000_000

    private var wantedPixels: CGFloat { slide.width * scale * max(traitCollection.displayScale, 1) }

    private var slidePixels: CGFloat {
        guard slide.height > 0 else { return 0 }
        return min(wantedPixels, (Self.maximumPixels * slide.width / slide.height).squareRoot()).rounded()
    }

    private func loadSlide() {
        let pixels = slidePixels
        guard boardPaper == nil, pixels > 0, shown?.look != look || abs(pixels - (shown?.pixels ?? 0)) > 1 else { return }
        shown = (look, pixels)
        slideTask?.cancel()
        slideTask = Task { [weak self, renderer = model.renderer, look] in
            let image = await renderer.image(of: look, region: CGRect(origin: .zero, size: look.size), pixels: pixels)
            guard !Task.isCancelled, let image else { return }
            self?.slideView.image = image
        }
    }

    /// `visible` in the coordinates of this page on screen.
    func loadDetail(visible: CGRect) {
        guard boardPaper == nil, wantedPixels > slidePixels * 1.05, scale > 0 else { return dropDetail() }
        let part = visible.intersection(slideView.frame)
        guard !part.isNull, part.width > 1, part.height > 1 else { return dropDetail() }
        let region = CGRect(x: part.minX / scale, y: part.minY / scale, width: part.width / scale, height: part.height / scale)
        let pixels = part.width * max(traitCollection.displayScale, 1)
        detailTask?.cancel()
        detailTask = Task { [weak self, renderer = model.renderer, look] in
            let image = await renderer.image(of: look, region: region, pixels: pixels)
            guard !Task.isCancelled, let self, let image else { return }
            detailView.image = image
            detailView.frame = part
        }
    }

    /// The page left the screen for good; a new one is made when it is back.
    func stopLoading() {
        slideTask?.cancel()
        farTask?.cancel()
        dropDetail()
    }

    private func dropDetail() {
        detailTask?.cancel()
        detailView.image = nil
    }

    // MARK: Marks

    func show(marks derivations: [(derivation: Derivation, number: Int)], open: UUID?, accent: UIColor) {
        while marks.count > derivations.count { marks.removeLast().removeFromSuperview() }
        while marks.count < derivations.count {
            let button = MarkButton()
            button.addTarget(self, action: #selector(openMark), for: .touchUpInside)
            addSubview(button)
            marks.append(button)
        }
        for (button, item) in zip(marks, derivations) {
            button.show(item.derivation, number: item.number, isOpen: item.derivation.id == open, accent: accent)
        }
        outline.layer.borderColor = accent.cgColor
        layoutMarks()
    }

    private func layoutMarks() {
        var taken: [CGPoint] = []
        for button in marks {
            guard let rect = button.derivation?.rect else { continue }
            let half = MarkButton.side / 2
            var center = CGPoint(
                x: min(rect.maxX * scale + half + 6, bounds.width - half - 2),
                y: max(rect.midY * scale, half + 2)
            )
            while taken.contains(where: { abs($0.x - center.x) < half * 2 && abs($0.y - center.y) < half * 2 }) {
                center.y += half * 2 + 4
            }
            taken.append(center)
            button.bounds = CGRect(x: 0, y: 0, width: half * 2, height: half * 2)
            button.center = center
        }
    }

    @objc private func openMark(_ button: MarkButton) {
        if let derivation = button.derivation { onOpen?(derivation) }
    }

    // MARK: Covers

    /// In a test they hide what is below them. Otherwise they are only an
    /// outline, so that nothing gets lost under them while writing.
    func show(covers list: [Cover], lifted: Set<UUID>, isTest: Bool, accent: UIColor) {
        while covers.count > list.count { covers.removeLast().removeFromSuperview() }
        while covers.count < list.count {
            let button = CoverButton(model: model)
            // The marks stay on top.
            insertSubview(button, aboveSubview: canvas)
            covers.append(button)
        }
        for (button, cover) in zip(covers, list) {
            button.show(cover, isLifted: lifted.contains(cover.id), isTest: isTest, accent: accent)
        }
        layoutCovers()
    }

    private func layoutCovers() {
        for button in covers {
            guard let rect = button.cover?.rect else { continue }
            button.frame = CGRect(
                x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale
            )
        }
    }

    // MARK: Words from maps

    func show(words list: [WordLink]) {
        guard list != words.map(\.link) else { return }
        words.forEach { $0.removeFromSuperview() }
        words = list.map { link in
            let view = WordLinkView(link) { [weak self] in self?.onWord?(link) }
            // Below the ink.
            insertSubview(view, aboveSubview: detailView)
            return view
        }
        layoutWords()
    }

    private func layoutWords() {
        for word in words { word.place(onScreen(word.link.rect), scale: scale, isDark: look.tint.isDark) }
    }

    private func word(at place: CGPoint) -> WordLink? {
        guard scale > 0 else { return nil }
        let point = CGPoint(x: place.x / scale, y: place.y / scale)
        return words.first { $0.link.rects.contains { $0.insetBy(dx: -4, dy: -6).contains(point) } }?.link
    }

    // MARK: Boxes

    /// The pencil writes over them, only in a test it taps too.
    func show(map: MapShown) {
        tap.allowedTouchTypes = map.isTest ? Self.fingers + [NSNumber(value: UITouch.TouchType.pencil.rawValue)] : Self.fingers
        mapView?.show(map)
    }

    /// First what lies on the paper, and then the box below it.
    private func tapMap(_ mapView: MapView, at place: CGPoint) {
        guard model.mode == .write else { return mapView.tapped(at: place) }
        model.endTyping()
        let item = item(at: place)
        model.chosenItem = item?.id
        guard item != nil else { return mapView.tapped(at: place) }
        model.map?.stopChoosing()
        opensMenu = true
        model.tools.activate(canvas)
    }

    // MARK: Items

    /// They lie between the paper and the ink. The chosen one has its frame,
    /// and the one that someone types in has its text field above everything.
    func show(items list: [PageItem], chosen: UUID?, typing: TypingState?, accent: UIColor) {
        let ids = Set(list.map(\.id))
        for (id, view) in items where !ids.contains(id) {
            view.removeFromSuperview()
            items[id] = nil
        }
        for item in list {
            let isNew = items[item.id] == nil, view = items[item.id] ?? PageItemView(item: item, folder: model.folder.url)
            items[item.id] = view
            // In the order of the list, below the ink.
            insertSubview(view, belowSubview: canvas)
            if itemFrame?.item.id != item.id || !isDragging { view.show(item, on: look.tint, scale: scale) }
            view.isHidden = item.id == typing?.item || isFar(view)
            if isNew, item.writing != nil, !melting.isEmpty {
                view.alpha = 0
                UIView.animate(withDuration: 0.3, delay: 0, options: .allowUserInteraction) { view.alpha = 1 }
            }
        }
        frameItem(list.first { $0.id == chosen }, accent: accent)
        typeIn(list.first { $0.id == typing?.item }, accent: accent)
    }

    private func layoutItems() {
        for view in items.values { view.show(view.item, on: look.tint, scale: scale) }
        if let itemFrame { itemFrame.show(itemFrame.item, page: pageSize, scale: scale) }
        if let textView, let item = typedItem.flatMap({ items[$0] })?.item {
            textView.show(scale: scale, width: item.wordsWidth)
            textView.frame = onScreen(item.rect)
        }
    }

    func onScreen(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
    }

    private var isDragging = false

    private func frameItem(_ item: PageItem?, accent: UIColor) {
        guard let item else {
            itemFrame?.removeFromSuperview()
            itemFrame = nil
            return
        }
        guard !isDragging else { return }
        if itemFrame?.item.id != item.id {
            itemFrame?.removeFromSuperview()
            let frame = ItemFrameView(item: item)
            frame.onChange = { [weak self] new, isEnd in self?.dragged(new, isEnd: isEnd) }
            frame.onEdit = { [weak self] in self?.edit() }
            frame.menu = { [weak self] in self?.itemMenu() ?? [] }
            addSubview(frame)
            itemFrame = frame
        }
        itemFrame?.tintColor = accent
        itemFrame?.show(item, page: pageSize, scale: scale)
        if opensMenu {
            opensMenu = false
            itemFrame?.layoutIfNeeded()
            itemFrame?.showMenu()
        }
    }

    private func dragged(_ new: PageItem, isEnd: Bool) {
        isDragging = !isEnd
        items[new.id]?.show(new, on: look.tint, scale: scale)
        itemFrame?.show(new, page: pageSize, scale: scale)
        if isEnd { model.change(new) }
    }

    private func typeIn(_ item: PageItem?, accent: UIColor) {
        if let old = textView, typedItem != item?.id {
            // Without a field of the page it does not end the new typing.
            textView = nil
            model.undoTyping = nil
            old.isHidden = true
            // The keyboard moves after the update. In the middle of it the
            // whole app can stop.
            Task {
                old.resignFirstResponder()
                old.removeFromSuperview()
            }
        }
        typedItem = item?.id
        guard let item, let text = item.text else { return }
        if textView == nil {
            let paper = TypedLook(
                scale: scale, colour: item.wordColour(on: look.tint), width: item.wordsWidth, folder: model.folder.url,
                pixels: max(traitCollection.displayScale, 1)
            )
            let view = ItemTextView(text, look: paper, cursor: model.typing?.start)
            if let note = item.noteTint { view.backgroundColor = note.color }
            view.onChange = { [weak self] in self?.model.typed($0) }
            view.onEnd = { [weak self, weak view] in
                if let view, self?.textView === view { self?.model.endTyping() }
            }
            view.onFormula = { [weak self] old, place in
                guard let model = self?.model, let item = model.item(model.typing?.item) else { return }
                model.wish = .formulaInWords(item, place, old: old)
            }
            addSubview(view)
            textView = view
            model.undoTyping = { [weak view] isRedo in if isRedo { view?.redoTyping() } else { view?.undoTyping() } }
            Task { [weak self] in
                await view.window?.menuIsGone()
                if self?.textView === view, view.window != nil { view.becomeFirstResponder() }
            }
        }
        textView?.tintColor = accent
        textView?.frame = onScreen(item.rect)
    }

    /// Where someone types, in the coordinates of this page on screen.
    var typingFrame: CGRect? {
        guard let textView else { return mapView?.typingFrame }
        guard let end = textView.selectedTextRange?.end else { return textView.frame }
        let line = textView.caretRect(for: end)
        guard !line.isNull, !line.isInfinite else { return textView.frame }
        return convert(line, from: textView).insetBy(dx: 0, dy: -PageItem.padding * scale)
    }

    private func item(at point: CGPoint) -> PageItem? {
        guard scale > 0 else { return nil }
        let onPaper = CGPoint(x: point.x / scale, y: point.y / scale)
        // The highest one, and a little around a small one.
        return model.items(on: number).last { $0.rect.insetBy(dx: -6, dy: -6).contains(onPaper) }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        model.comesToFront()
        if let mapView { return tapMap(mapView, at: gesture.location(in: self)) }
        guard model.mode == .write else {
            // In a test nothing happens by accident.
            guard model.mode == .read else { return }
            if let source = item(at: gesture.location(in: self))?.source {
                model.wish = .source(source)
            } else if let word = word(at: gesture.location(in: self)) {
                onWord?(word)
            } else if let highlight = highlight(at: gesture.location(in: self)) {
                onPiece?(model.piece(of: highlight))
            }
            return
        }
        model.endTyping()
        let item = item(at: gesture.location(in: self))
        model.chosenItem = item?.id
        guard item != nil else {
            if let word = word(at: gesture.location(in: self)) {
                onWord?(word)
            } else if let highlight = highlight(at: gesture.location(in: self)) { onPiece?(model.piece(of: highlight)) }
            return
        }
        opensMenu = true
        model.tools.activate(canvas)
    }

    private func edit() {
        guard let item = model.item(model.chosenItem) else { return }
        switch item.content {
        case .text, .note: model.type(in: item)
        case .formula: model.wish = .formula(PageSpot(page: number, point: item.rect.origin), item: item)
        case .picture: break
        }
    }

    private func itemMenu() -> [UIMenuElement] {
        guard let item = model.item(model.chosenItem) else { return [] }
        return ItemMenu(item: item, model: model) { [weak self] in self?.edit() }.elements
    }

    // MARK: Words

    func show(selected rects: [CGRect]) {
        // While someone drags, only the finger decides.
        guard selectionStart == nil else { return }
        draw(selected: rects)
    }

    private func draw(selected rects: [CGRect]) {
        selected = rects
        let path = CGMutablePath()
        for rect in rects { path.addRect(onScreen(rect.insetBy(dx: -2, dy: -1))) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        selection.fillColor = tintColor.withAlphaComponent(0.25).cgColor
        selection.path = path
        CATransaction.commit()
    }

    /// Holding a word selects it, and dragging takes more.
    @objc private func pressed(_ gesture: UILongPressGestureRecognizer) {
        guard scale > 0 else { return }
        let place = gesture.location(in: self), point = CGPoint(x: place.x / scale, y: place.y / scale)
        switch gesture.state {
        case .began:
            guard let word = model.words(from: point, to: point, on: number) else {
                // Nothing is printed here.
                gesture.isEnabled = false
                gesture.isEnabled = true
                return
            }
            selectionStart = point
            draw(selected: word.lines)
            UISelectionFeedbackGenerator().selectionChanged()
        case .changed:
            guard let start = selectionStart, let words = model.words(from: start, to: point, on: number), words.lines != selected else { return }
            draw(selected: words.lines)
        case .ended:
            guard let start = selectionStart, let words = model.words(from: start, to: point, on: number) else { return }
            selectionStart = nil
            onPiece?(words)
            // Nobody asked for a menu.
            if model.piece == nil { draw(selected: []) }
        default:
            guard selectionStart != nil else { return }
            selectionStart = nil
            draw(selected: [])
        }
    }

    private func highlight(at place: CGPoint) -> Highlight? {
        guard scale > 0 else { return nil }
        return model.highlight(at: CGPoint(x: place.x / scale, y: place.y / scale), on: number)
    }

    /// Frames a formula or a search result.
    func highlight(_ rect: CGRect?) {
        outline.isHidden = rect == nil
        guard let rect else { return }
        outline.frame = CGRect(
            x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale
        ).insetBy(dx: -5, dy: -5)
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        model.comesToFront()
        model.endTyping()
        model.chosenItem = nil
        model.tools.began(on: canvas)
        model.map?.pen.touched()
        mapView?.penCameDown()
        stroke?.cancel()
        stroke = Task { [weak self] in
            repeat { try? await Task.sleep(for: .milliseconds(500)) } while !Task.isCancelled && self?.isWriting == true
            guard !Task.isCancelled else { return }
            self?.showLateInk()
            self?.wrote()
        }
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        stroke?.cancel()
        wrote()
    }

    private func wrote() {
        model.tools.ended()
        model.map?.pen.touched()
        model.contentChanged(on: number)
        // On a map its boxes turn into type instead.
        if model.map == nil { model.liveType?.wrote(on: number) }
        onWritingEnd?()
    }

    /// On a map its own pen finds out what a line was meant to do.
    private func fulfil(_ wish: PenWish) -> Bool {
        guard model.map == nil else { return true }
        guard case .crossOut(let line, let scribble, let gone) = wish else { return false }
        return model.crossOut(line, scribble, gone, on: key)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        if before != nil { showLateInk() }
        model.record(canvasView.drawing, for: key)
        model.map?.pen.inkChanged()
        loadFarInk(after: 2.5)
    }
}

extension PageView: UIGestureRecognizerDelegate {
    /// Only where there is something to choose, or to leave.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if touch.view is UIControl { return false }
        for own in [itemFrame, textView] where own != nil && touch.view?.isDescendant(of: own ?? self) == true { return false }
        let place = touch.location(in: self), item = item(at: place)
        if gesture === press {
            // A finger that draws, the lasso and a pencil have their own use
            // for a long touch.
            guard item == nil, model.mode != .test, model.typing == nil else { return false }
            return model.mode == .read || (touch.type != .pencil && !model.tools.allowsFinger && !(canvas.tool is PKLassoTool))
        }
        if let mapView, let map = model.map {
            // The hand that lies on the paper to write means nothing.
            guard model.mode == .write else { return mapView.wantsTap(at: place) }
            return map.pen.isResting && !MapView.isPalm(touch) && (item != nil || model.chosenItem != nil || model.typing != nil || mapView.wantsTap(at: place))
        }
        return switch model.mode {
        case .write:
            item != nil || model.chosenItem != nil || model.typing != nil || word(at: place) != nil || highlight(at: place) != nil
        case .read: item?.source != nil || word(at: place) != nil || highlight(at: place) != nil
        case .test: false
        }
    }

    /// A finger that draws waits here, or a touch would leave a dot. A pencil
    /// never waits.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        model.tools.allowsFinger && other === canvas.drawingGestureRecognizer
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // The page must not scroll while a finger selects words.
        !(gesture === press && other is UIPanGestureRecognizer)
    }
}

/// The numbered mark beside a formula.
final class MarkButton: UIButton {
    static let side: CGFloat = 30
    private(set) var derivation: Derivation?

    /// Small to look at, 44 points to touch.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min((bounds.width - 44) / 2, 0), dy: min((bounds.height - 44) / 2, 0)).contains(point)
    }

    func show(_ derivation: Derivation, number: Int, isOpen: Bool, accent: UIColor) {
        self.derivation = derivation
        var style = UIButton.Configuration.filled()
        style.cornerStyle = .capsule
        style.contentInsets = .zero
        style.baseBackgroundColor = isOpen ? accent : .white
        style.baseForegroundColor = isOpen ? .white : accent
        style.background.strokeColor = accent
        style.background.strokeWidth = 2
        style.attributedTitle = AttributedString(
            "\(number)", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .bold)])
        )
        configuration = style
        accessibilityLabel = L("Derivation \(number)")
        accessibilityIdentifier = "subjects.mark.\(number)"
    }
}
