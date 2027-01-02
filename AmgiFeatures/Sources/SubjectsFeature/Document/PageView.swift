//
//  PageView.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import PencilKit
import Theme
import UIKit

private final class WritingGuidesView: UIView {
    private struct Look: Equatable {
        var bounds: CGRect
        var areas: [CGRect]
        var scale: CGFloat
        var isDark: Bool
        var bandLow: CGFloat
        var bandHigh: CGFloat
    }

    private let guide = CAShapeLayer()
    private var lastLook: Look?
    private var isLive = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        guide.fillColor = nil
        guide.lineWidth = 1.25
        guide.lineDashPattern = [4, 3]
        guide.lineCap = .round
        guide.opacity = 0
        layer.addSublayer(guide)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(in areas: [CGRect], scale: CGFloat, isDark: Bool, visible: CGRect? = nil) {
        let spacing = WritingGuide.spacing * scale
        guard spacing >= 6, !areas.isEmpty else { return hide() }
        // On very tall pages, only tessellate dashed lines near the viewport.
        let bandLow: CGFloat
        let bandHigh: CGFloat
        if bounds.height > 2000, let visible, !visible.isNull {
            let buffer = max(visible.height, 800)
            let wantedLow = max(bounds.minY, visible.minY - buffer)
            let wantedHigh = min(bounds.maxY, visible.maxY + buffer)
            if !isLive, let lastLook, lastLook.bounds == bounds, lastLook.areas == areas,
               abs(lastLook.scale - scale) < 0.001, lastLook.isDark == isDark,
               visible.minY >= lastLook.bandLow + 100 || lastLook.bandLow <= bounds.minY + 1,
               visible.maxY <= lastLook.bandHigh - 100 || lastLook.bandHigh >= bounds.maxY - 1 {
                return
            }
            bandLow = wantedLow
            bandHigh = wantedHigh
        } else {
            bandLow = bounds.minY
            bandHigh = bounds.maxY
        }
        let look = Look(bounds: bounds, areas: areas, scale: scale, isDark: isDark, bandLow: bandLow, bandHigh: bandHigh)
        if !isLive, look == lastLook, guide.opacity > 0 { return }
        lastLook = look
        isLive = false
        let path = CGMutablePath()
        for area in areas where !area.isEmpty {
            let minY = max(area.minY, bandLow)
            let maxY = min(area.maxY, bandHigh)
            guard minY < maxY else { continue }
            let first = (minY / spacing).rounded(.up) * spacing
            for y in stride(from: first, to: maxY, by: spacing) {
                path.move(to: CGPoint(x: area.minX, y: y))
                path.addLine(to: CGPoint(x: area.maxX, y: y))
            }
        }
        show(path, isDark: isDark, opacity: 0.16)
    }

    func showLive(at point: CGPoint, scale: CGFloat, isDark: Bool) {
        let reach = min(max(72 * scale, 44), 100)
        let left = max(bounds.minX, point.x - reach)
        let right = min(bounds.maxX, point.x + reach)
        guard left < right, bounds.minY <= point.y, point.y <= bounds.maxY else { return hide() }
        isLive = true
        lastLook = nil
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: point.y))
        path.addLine(to: CGPoint(x: right, y: point.y))
        show(path, isDark: isDark, opacity: 0.42)
    }

    private func show(_ path: CGPath, isDark: Bool, opacity: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        guide.frame = bounds
        guide.path = path
        guide.strokeColor = (isDark ? UIColor.white : UIColor.black).withAlphaComponent(opacity).cgColor
        guide.opacity = 1
        CATransaction.commit()
    }

    func hide() {
        lastLook = nil
        isLive = false
        if guide.opacity != 0 { guide.opacity = 0 }
    }
}

/// One page: the slide or paper, extra paper below it, the ink and the marks
/// of its derivations.
final class PageView: UIView, PKCanvasViewDelegate {
    let number: Int
    /// Tells pages of a notebook apart when their numbers change.
    let key: InkKey
    let canvas: PaperCanvasView
    var isWriting: Bool { model.tools.isWriting(on: canvas) }
    private(set) var showsInk = false
    /// A line that is cancelled has no end for PencilKit, but it has one here.
    private var stroke: Task<Void, Never>?
    private var firstStrokeInWriting: Int?
    private var isAdjustingInk = false
    /// What was on the paper when other ink came during a line.
    private var before: PKDrawing?
    /// Until the eraser is lifted: what was there when it came down.
    private var inkBefore: PKDrawing?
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
    /// Another page below the finger.
    var onOther: ((CGPoint) -> PageView?)?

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
    /// Where the slide ends and empty paper begins: below it, left and right.
    private let edges = [UIView(), UIView(), UIView()]
    /// Over the words that someone selects.
    private let selection = CAShapeLayer()
    private let writingGuides = WritingGuidesView()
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
    private(set) var hands: PageHands?
    /// When the pencil was last on this page or close above it.
    private var lastPen = Date.distantPast
    /// What goes along with a thing that a finger holds.
    private var carried: Carried?

    private struct Carried {
        var ink: UIImageView?
        var items: [PageItemView]
        var isFramed: Bool
    }

    private var previewView: PreviewView?
    private var previewArea = CGRect.zero
    private let outline = UIView()
    /// What the outline is around, in the coordinates of `PaperLayout`.
    private var framed: CGRect?
    private var words: [WordLinkView] = []
    private var marks: [MarkButton] = []
    private var covers: [CoverButton] = []
    private var items: [UUID: PageItemView] = [:]
    private var itemFrame: ItemFrameView?
    /// Around handwriting or several things, and what is in it.
    private var pickFrame: ItemFrameView?
    private var shownPick: Picked?
    private var pickParts: [CGRect] = []
    private var pickMenu: Task<Void, Never>?
    /// The box that a finger draws, or the loop of the lasso, and a glow over
    /// what is in it.
    private let areaLine = CAShapeLayer()
    private let glow = CAShapeLayer()
    private let inkGlow = CAShapeLayer()
    private let lasso = LassoRecognizer()
    private var paperMenu: PaperMenu?
    private var mapIsTest = false
    /// The lasso is in the hand, so the pencil chooses and does not write.
    private(set) var hasLasso = false
    private var textView: ItemTextView?
    private var shownTyping: TypingState?
    private var typedItem: UUID? { shownTyping?.item }
    /// What was just touched shows its menu at once.
    var opensMenu = false
    /// All of its paper, also what lies beside the slide.
    private(set) var paper = CGRect.zero
    private var look: PageLook
    private var slide = CGSize.zero
    private(set) var scale: CGFloat = 0
    /// The part of the page on the screen, in its own coordinates.
    private(set) var seen: CGRect?
    private var isLoading = true
    private var passing: Task<Void, Never>?
    private var shown: (look: PageLook, pixels: CGFloat)?
    private var slideTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?
    private lazy var pencilGuard = PencilGuard(paper: canvas)

    init(number: Int, model: DocumentModel) {
        self.number = number
        self.model = model
        key = model.key(of: number)
        look = model.look(of: number)
        boardPaper = model.isBoard ? BoardPaperView() : nil
        let pageCanvas = PaperCanvasView(frame: .zero)
        canvas = pageCanvas
        mapView = model.map.map { MapView(model: model, map: $0, canvas: pageCanvas) }
        super.init(frame: .zero)
        clipsToBounds = true
        farInk.isHidden = true
        edges.forEach { $0.backgroundColor = .separator }
        outline.isHidden = true
        outline.layer.borderWidth = 2
        outline.layer.cornerRadius = 6
        for view in [slideView, detailView, boardPaper, farInk].compactMap(\.self) + edges + [outline] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        if let mapView {
            insertSubview(mapView, belowSubview: farInk)
        }
        canvas.isScrollEnabled = false
        canvas.accessibilityIdentifier = "subjects.page.\(number + 1)"
        canvas.accessibilityLabel = L("Page \(model.index.name(of: number))")
        addSubview(canvas)
        insertSubview(writingGuides, aboveSubview: canvas)
        if let mapView { addSubview(mapView.controls) }
        canvas.delegate = self
        canvas.onWish = { [weak self] in
            guard let self else { return true }
            return fulfil($0.moved(by: canvas.toPage))
        }
        canvas.onErase = { [weak self] rubber, isEnd in
            guard let self else { return }
            rub(rubber?.moved(by: canvas.toPage), isEnd: isEnd)
        }
        canvas.onScratch = { [weak self] in self?.doomed(by: $0, $1) ?? [] }
        let mapPen = model.map?.pen
        canvas.onTrail = { [weak mapPen] points in mapPen?.trail(points) }
        if mapPen != nil {
            canvas.hasBoxes = true
        }
        canvas.set(shift: model.layout.side.left)
        canvas.load(model.drawing(for: key))
        isLoading = false
        colourPaper()
        model.tools.attach(canvas, takesTaps: false)
        tap.addTarget(self, action: #selector(tapped))
        tap.allowedTouchTypes = Self.fingers
        tap.delegate = self
        addGestureRecognizer(tap)
        if model.canHighlight { addGestureRecognizer(press) }
        hands = PageHands(page: self, model: model, map: mapView)
        paperMenu = PaperMenu(page: self, model: model)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovers))
        hover.cancelsTouchesInView = false
        hover.delegate = self
        addGestureRecognizer(hover)
        lasso.mayStart = { [weak self] in self?.hands?.isFrame(at: $0) != true }
        lasso.addTarget(self, action: #selector(lassoed))
        lasso.isEnabled = false
        addGestureRecognizer(lasso)
        // The sharp part of a slide would hide it.
        layer.insertSublayer(selection, above: detailView.layer)
        inkGlow.fillColor = nil
        inkGlow.lineCap = .round
        inkGlow.lineJoin = .round
        for line in [glow, inkGlow, areaLine] {
            line.zPosition = 1
            layer.addSublayer(line)
        }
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
    /// - Parameters:
    ///   - corner: of the slide, among all pages.
    ///   - paper: seen from there. What lies on the left has places below zero,
    ///     so the slide and everything on it stay where they are.
    func place(at corner: CGPoint, paper: CGRect, slide: CGSize, scale: CGFloat) {
        let frame = CGRect(
            x: (corner.x + paper.minX) * scale, y: (corner.y + paper.minY) * scale, width: paper.width * scale, height: paper.height * scale
        )
        guard frame != self.frame || scale != self.scale || slide != self.slide || paper != self.paper else { return }
        if scale != self.scale { dropDetail() }
        self.frame = frame
        bounds.origin = CGPoint(x: paper.minX * scale, y: paper.minY * scale)
        writingGuides.frame = bounds
        self.paper = paper
        self.slide = slide
        self.scale = scale
        showWritingGuides()
        slideView.frame = onScreen(CGRect(x: -look.side.left, y: 0, width: slide.width + look.side.left + look.side.right, height: slide.height))
        layoutEdges()
        // The zoom of a canvas without a size would be lost.
        if canvas.frame.isEmpty {
            canvas.frame = CGRect(x: bounds.minX, y: 0, width: min(bounds.width, 100), height: min(bounds.height, 100))
        }
        isLoading = true
        canvas.set(shift: -paper.minX)
        isLoading = false
        canvas.setPaper(size: paper.size, scale: scale)
        mapView?.place(scale: scale)
        layoutMarks()
        layoutOutline()
        if let previewView { previewView.place(below: onScreen(previewArea), in: room) }
        layoutCovers()
        layoutItems()
        layoutWords()
        farInk.frame = onScreen(farRect)
        show(selected: selected)
        loadSlide()
    }

    private func layoutEdges() {
        let slide = slideView.frame, sides = [slide.maxY < bounds.maxY - 1, bounds.minX < slide.minX - 1, slide.maxX < bounds.maxX - 1]
        let lines = [
            CGRect(x: 0, y: slide.maxY, width: slide.width, height: 1), CGRect(x: -1, y: 0, width: 1, height: slide.height),
            CGRect(x: slide.maxX, y: 0, width: 1, height: slide.height),
        ]
        for (number, edge) in edges.enumerated() {
            edge.frame = lines[number]
            edge.isHidden = !sides[number]
        }
    }

    /// Ink that did not come from the pen. New paper under a line that is being
    /// drawn would end it, so it waits for the end of the line.
    func show(ink: PKDrawing) {
        if isWriting {
            before = canvas.ink
        } else if canvas.ink != ink {
            firstStrokeInWriting = nil
            canvas.ink = ink
        }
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
        canvas.ink = PKDrawing(strokes: model.drawing(for: key).strokes + canvas.ink.strokes.filter { !old.contains($0.path.creationDate) })
    }

    /// `visible` is the screen in the coordinates of this page.
    func showInk(visible: CGRect) {
        seen = visible
        for view in items.values { view.show(visible: visible) }
        if writingGuides.bounds.height > 2000 { showWritingGuides() }
        guard !isWriting else { return }
        canvas.cover(visible: visible, from: bounds.origin)
        showsInk = true
    }

    // MARK: Boards

    /// `visible` as in `showInk`, also during a pinch: then `pinch` is not 1.
    func showBoard(visible: CGRect, pinch: CGFloat) {
        guard let boardPaper, let paper = look.paper, scale > 0 else { return }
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
        if window != nil {
            pencilGuard.hold()
            showWritingGuides()
            loadSlide()
        } else {
            pencilGuard.release()
            writingGuides.hide()
        }
    }

    func showWritingGuides() {
        guard mapView == nil, model.mode == .write, model.index.showsWritingGuides == true else { return writingGuides.hide() }
        let paper = writingGuides.bounds
        let areas: [CGRect]
        if case .pdf = look.base {
            let slide = writingGuides.convert(onScreen(CGRect(origin: .zero, size: slide)), from: self)
            areas = WritingGuide.areas(in: paper, outside: slide)
        } else {
            areas = [paper]
        }
        let visible = seen.map { writingGuides.convert($0, from: self) }
        writingGuides.show(in: areas, scale: scale, isDark: look.tint.isDark, visible: visible)
    }

    private func showLiveWritingGuide(for stroke: PKStroke) {
        guard stroke.ink.inkType != .marker else { return }
        let bounds = stroke.renderBounds
        let point = CGPoint(x: bounds.midX * scale, y: WritingGuide.nearest(to: bounds.maxY) * scale)
        writingGuides.showLive(at: writingGuides.convert(point, from: self), scale: scale, isDark: look.tint.isDark)
    }

    // MARK: Pictures

    /// About 32 MB for one page.
    private static let maximumPixels: CGFloat = 8_000_000

    private var wantedPixels: CGFloat { slideView.bounds.width * max(traitCollection.displayScale, 1) }

    private var slidePixels: CGFloat {
        guard slide.height > 0 else { return 0 }
        return min(wantedPixels, (Self.maximumPixels * look.area.width / slide.height).squareRoot()).rounded()
    }

    private func loadSlide() {
        let pixels = slidePixels
        guard boardPaper == nil, pixels > 0, shown?.look != look || abs(pixels - (shown?.pixels ?? 0)) > 1 else { return }
        shown = (look, pixels)
        slideTask?.cancel()
        slideTask = Task { [weak self, renderer = model.renderer, look] in
            let image = await renderer.image(of: look, region: look.area, pixels: pixels)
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
                x: min(rect.maxX * scale + half + 6, bounds.maxX - half - 2),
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

    /// Something has a frame or a cursor, so a tap beside it means something.
    private var isInUse: Bool { model.chosenItem != nil || model.picked != nil || model.typing != nil || hasLasso }

    /// The pencil writes over the paper. In a test and with the lasso it taps
    /// too.
    private func setTaps() {
        let types = mapIsTest || hasLasso ? Self.fingers + [NSNumber(value: UITouch.TouchType.pencil.rawValue)] : Self.fingers
        if tap.allowedTouchTypes != types { tap.allowedTouchTypes = types }
    }

    func show(map: MapShown) {
        mapIsTest = map.isTest
        setTaps()
        mapView?.show(map)
    }

    /// First what lies on the paper, and then the box below it.
    private func tapMap(_ mapView: MapView, at place: CGPoint) {
        guard model.mode == .write else { return mapView.tapped(at: place) }
        model.endTyping()
        let item = item(at: place)
        if item != nil || !mapView.hasBox(at: place), tapMore(at: place) { return }
        guard let item else {
            model.stopChoosing()
            return mapView.tapped(at: place)
        }
        model.map?.stopChoosing()
        choose(item)
    }

    /// The first tap chooses it, and one more changes its words.
    private func choose(_ item: PageItem) {
        let isAgain = model.chosenItem == item.id
        model.chosenItem = item.id
        model.tools.activate(canvas)
        if isAgain, item.text != nil { return edit() }
        guard isAgain else { return opensMenu = true }
        showItemMenu()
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
        let wantedOrder = list.map(\.id)
        let currentOrder = subviews.compactMap { ($0 as? PageItemView)?.item.id }
        let needsReorder = currentOrder != wantedOrder
        for item in list {
            let isNew = items[item.id] == nil, view = items[item.id] ?? PageItemView(item: item, folder: model.folder.url)
            items[item.id] = view
            // In the order of the list, below the ink.
            if isNew || needsReorder { insertSubview(view, belowSubview: canvas) }
            if hands?.holds(item.id) != true { view.show(item, on: look.tint, scale: scale, visible: seen) }
            view.isHidden = item.id == typing?.item || isFar(view)
            if isNew, item.writing != nil, !melting.isEmpty {
                view.alpha = 0
                UIView.animate(withDuration: 0.3, delay: 0, options: .allowUserInteraction) { view.alpha = 1 }
            }
        }
        frameItem(list.first { $0.id == chosen }, accent: accent)
        let item = list.first { $0.id == typing?.item }
        typeIn(item, typing: item == nil ? nil : typing, accent: accent)
    }

    private func layoutItems() {
        for view in items.values where hands?.holds(view.item.id) != true { view.show(view.item, on: look.tint, scale: scale, visible: seen) }
        itemFrame?.place(scale: scale)
        pickFrame?.place(scale: scale)
        drawGlow()
        if let textView, let item = typedItem.flatMap({ items[$0] })?.item {
            textView.show(scale: scale, width: item.wordsWidth)
            textView.frame = onScreen(item.rect)
        }
    }

    func onScreen(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
    }

    private func frameItem(_ item: PageItem?, accent: UIColor) {
        guard let item else {
            itemFrame?.removeFromSuperview()
            itemFrame = nil
            return
        }
        if itemFrame?.item?.id != item.id {
            itemFrame?.removeFromSuperview()
            let frame = ItemFrameView(item: item)
            frame.menu = { [weak self] in self?.itemMenu() ?? [] }
            addSubview(frame)
            itemFrame = frame
        }
        itemFrame?.tintColor = accent
        itemFrame?.show(hands?.shownItem.flatMap { $0.id == item.id ? $0 : nil } ?? item, scale: scale)
        if opensMenu {
            opensMenu = false
            showItemMenu()
        }
    }

    // MARK: In the hand

    /// The screen, for how large a thing looks on it.
    var screen: CGSize { window?.bounds.size ?? bounds.size }

    /// Whether a finger means something. The hand that lies on the paper to
    /// write does not.
    var handIsFree: Bool {
        !isWriting && model.map?.pen.isResting != false && Date.now.timeIntervalSince(lastPen) > 0.5
    }

    func isTyping(at touch: UITouch) -> Bool {
        if let textView, touch.view?.isDescendant(of: textView) == true { return true }
        return mapView?.isTyping(at: touch) == true
    }

    /// At once, and not only when the model has told everyone.
    func frame(_ item: PageItem) {
        opensMenu = false
        frameItem(item, accent: tintColor)
        itemFrame?.hideMenu()
    }

    func showItemMenu() {
        itemFrame?.layoutIfNeeded()
        itemFrame?.showMenu()
    }

    /// A move or a new size of the whole thing needs no new picture.
    func show(held item: PageItem, from old: PageItem, isDrawnAgain: Bool) {
        guard let view = items[item.id] else { return }
        if isDrawnAgain {
            view.transform = .identity
            view.show(item, on: look.tint, scale: scale)
        } else {
            carry(view, by: item.way(from: old))
        }
        itemFrame?.show(item, scale: scale)
    }

    func letGo(_ id: UUID, _ item: PageItem) {
        items[id]?.transform = .identity
        items[id]?.show(item, on: look.tint, scale: scale)
        if itemFrame?.item?.id == id { itemFrame?.show(item, scale: scale) }
    }

    /// The ink that goes along becomes a picture, so that it follows the finger
    /// as fast as the thing itself.
    func pickUp(_ load: ItemLoad, boxes: Set<UUID> = []) {
        putDown()
        let strokes = canvas.ink.strokes, isFramed = framed.map { rect in boxes.contains { model.map?.plan.rects[$0]?.intersects(rect) == true } } ?? false
        var picture: UIImageView?
        if !load.ink.isEmpty, load.ink.allSatisfy(strokes.indices.contains), !isWriting {
            let ink = PKDrawing(strokes: load.ink.sorted().map { strokes[$0] }), rect = ink.bounds.insetBy(dx: -4, dy: -4), shown = onScreen(rect)
            let pixels = min(max(traitCollection.displayScale, 1), (Self.largestMelt * 2 / max(shown.width * shown.height, 1)).squareRoot())
            let view = UIImageView(image: ink.picture(of: rect, scale: scale * pixels, isDark: look.tint.isDark))
            view.frame = shown
            view.isUserInteractionEnabled = false
            insertSubview(view, aboveSubview: canvas)
            picture = view
            isLoading = true
            canvas.ink = PKDrawing(strokes: strokes.enumerated().filter { !load.ink.contains($0.offset) }.map(\.element))
            isLoading = false
        }
        carried = Carried(ink: picture, items: load.items.compactMap { items[$0] }, isFramed: isFramed)
    }

    /// - Parameter way: on the paper, from where the thing was.
    func carry(_ way: CGAffineTransform) {
        guard let carried else { return }
        for view in carried.items { carry(view, by: way) }
        if let ink = carried.ink { carry(ink, by: way) }
        if carried.isFramed { carry(outline, by: way) }
    }

    private func carry(_ view: UIView, by way: CGAffineTransform) {
        guard scale > 0 else { return }
        let old = view.center, new = CGPoint(x: old.x / scale, y: old.y / scale).applying(way)
        view.transform = CGAffineTransform(scaleX: way.a, y: way.d)
            .concatenating(CGAffineTransform(translationX: new.x * scale - old.x, y: new.y * scale - old.y))
    }

    /// What a finger holds can also lie over the next page.
    func reaches(beyond: Bool) {
        guard clipsToBounds == beyond else { return }
        clipsToBounds = !beyond
        layer.zPosition = beyond ? 1 : 0
    }

    /// These are on another page now.
    func handOver(_ ids: Set<UUID>) {
        for id in ids { items[id]?.isHidden = true }
        frameItem(nil, accent: tintColor)
        frame(nil as Picked?)
    }

    /// Everything is where the model has it now.
    func putDown(isDone: Bool = false) {
        guard let carried else { return reaches(beyond: false) }
        self.carried = nil
        for view in carried.items { view.transform = .identity }
        layoutItems()
        outline.transform = .identity
        layoutOutline()
        guard let ink = carried.ink else { return reaches(beyond: false) }
        let drawing = model.drawing(for: key)
        if canvas.ink != drawing { show(ink: drawing) }
        guard isDone, window != nil else {
            reaches(beyond: false)
            return ink.removeFromSuperview()
        }
        // The paper needs a moment to draw it there.
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            ink.removeFromSuperview()
            if self.carried == nil { reaches(beyond: false) }
        }
    }

    func hideOutline() { outline.isHidden = true }

    // MARK: Several things

    func onPaper(_ point: CGPoint) -> CGPoint { scale > 0 ? CGPoint(x: point.x / scale, y: point.y / scale) : point }

    func show(picked: Picked?, accent: UIColor) {
        // In the hand only the finger decides.
        guard hands?.shownFrame == nil else { return }
        let new = picked?.page == number ? picked : nil
        if new != shownPick { frame(new, accent: accent) }
        guard new != nil, opensMenu || model.opensPickMenu else { return }
        opensMenu = false
        model.opensPickMenu = false
        showPickMenu()
    }

    /// At once, and not only when the model has told everyone.
    func frame(_ picked: Picked?) { frame(picked, accent: tintColor) }

    private func frame(_ picked: Picked?, accent: UIColor) {
        pickMenu?.cancel()
        shownPick = picked
        pickParts = picked.map { selection in
            model.items(on: number).filter { selection.items.contains($0.id) }.map(\.shownRect)
        } ?? []
        showSelectedInk(picked)
        drawGlow()
        guard let picked else {
            pickFrame?.removeFromSuperview()
            pickFrame = nil
            return
        }
        let view = pickFrame ?? ItemFrameView()
        if pickFrame == nil {
            view.menu = { [weak self] in
                guard let model = self?.model, let picked = model.picked else { return [] }
                return PickMenu(picked: picked, model: model).elements
            }
            addSubview(view)
            pickFrame = view
        }
        view.tintColor = accent
        view.show(picked.rect, scale: scale)
    }

    func moveFrame(to rect: CGRect) {
        pickFrame?.hideMenu()
        pickFrame?.show(rect, scale: scale)
        if inkGlow.path != nil { showSelectedInk(nil) }
        guard !pickParts.isEmpty else { return }
        pickParts = []
        drawGlow()
    }

    func showPickMenu() {
        pickMenu?.cancel()
        pickFrame?.layoutIfNeeded()
        pickFrame?.showMenu()
    }

    /// Its menu opens beside it.
    func choose(_ piece: Piece) { onPiece?(piece) }

    func showPaperMenu(at place: CGPoint) { paperMenu?.show(at: onPaper(place)) }

    func chooseEverything() {
        opensMenu = true
        model.pickEverything(on: number)
    }

    /// - Parameter area: `nil` when the finger is up.
    /// - Parameter parts: `nil` when it is still the same.
    func show(area: CGRect?, parts: [CGRect]?) {
        if let parts {
            pickParts = parts
            drawGlow()
        }
        draw(line: area.map { CGPath(roundedRect: onScreen($0), cornerWidth: 10, cornerHeight: 10, transform: nil) }, isDashed: false)
    }

    /// Trace just the selected ink. Filling stroke bounds used to tint the
    /// entire inside of a rectangle, including unselected equations.
    private func showSelectedInk(_ picked: Picked?) {
        let path = CGMutablePath()
        if let picked, !picked.ink.isEmpty {
            for stroke in model.strokes(of: picked) {
                for part in stroke.visibleInk(step: 3) {
                    path.addLines(between: part.points)
                }
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        inkGlow.path = path.isEmpty ? nil : path
        CATransaction.commit()
    }

    private func drawGlow() {
        let path = CGMutablePath()
        // On a full page nobody sees their corners, and they take time.
        let isRound = pickParts.count < 200
        for rect in pickParts {
            let shown = onScreen(rect).insetBy(dx: -3, dy: -3)
            guard isRound else {
                path.addRect(shown)
                continue
            }
            path.addRoundedRect(in: shown, cornerWidth: min(6, shown.width / 2), cornerHeight: min(6, shown.height / 2))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if inkGlow.path != nil, scale > 0 {
            inkGlow.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            inkGlow.lineWidth = 8 / scale
            inkGlow.strokeColor = tintColor.withAlphaComponent(0.28).cgColor
        }
        glow.fillColor = tintColor.withAlphaComponent(0.14).cgColor
        glow.path = pickParts.isEmpty ? nil : path
        CATransaction.commit()
    }

    private func draw(line path: CGPath?, isDashed: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        areaLine.strokeColor = tintColor.cgColor
        areaLine.fillColor = tintColor.withAlphaComponent(isDashed ? 0.06 : 0.1).cgColor
        areaLine.lineWidth = 2
        areaLine.lineDashPattern = isDashed ? [8, 6] : nil
        areaLine.path = path
        CATransaction.commit()
    }

    /// With the lasso the canvas has no touches: its own one leaves typed words
    /// behind.
    func show(lasso isOn: Bool) {
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue), types = model.tools.allowsFinger ? Self.fingers + [pencil] : [pencil]
        if lasso.allowedTouchTypes != types { lasso.allowedTouchTypes = types }
        hands?.takesPencil(isOn)
        guard isOn != hasLasso else { return }
        hasLasso = isOn
        lasso.isEnabled = isOn
        setTaps()
    }

    @objc private func lassoed(_ gesture: LassoRecognizer) {
        // The hand beside the pencil means nothing.
        lastPen = .now
        switch gesture.state {
        case .began, .changed:
            if gesture.state == .began {
                model.comesToFront()
                hands?.penCameDown()
                model.stopChoosing()
            }
            let line = CGMutablePath()
            line.addLines(between: gesture.points)
            draw(line: line, isDashed: true)
        case .ended:
            draw(line: nil, isDashed: true)
            if let area = LassoRecognizer.area(of: gesture.points.map(onPaper)) { hands?.pick(in: area) }
        default: draw(line: nil, isDashed: true)
        }
    }

    /// A lasso tap retargets the selection. Outside lasso mode, a tap adds or removes one thing.
    /// - Returns: `false` when the tap means something else.
    private func tapMore(at place: CGPoint) -> Bool {
        let hasPicked = model.picked?.page == number, item = item(at: place)
        guard hasPicked || (model.addsMore && model.item(model.chosenItem)?.page == number) || hasLasso else { return false }
        var load = ItemLoad()
        if hasLasso || item == nil {
            load.ink = model.writing(at: onPaper(place), on: number, reach: PageHands.reach / max(scale, 0.01))
        }
        if load.ink.isEmpty, let item {
            guard hasPicked || model.addsMore else { return false }
            load.items = [item.id]
        }
        if load.isEmpty || model.isAllPicked(load) {
            guard hasPicked, hands?.isFrame(at: place) == true else { return false }
            showPickMenu()
            return true
        }
        // A fresh lasso tap targets just one object. A loop explicitly selects a group.
        if hasLasso { model.pick(load, on: number) } else { model.pickAlso(load, on: number) }
        frame(model.picked)
        // Someone who taps one thing after the other needs no menu between.
        pickMenu = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled, self?.model.picked != nil { self?.showPickMenu() }
        }
        return true
    }

    /// The pencil comes close: from here on it writes, also over a field that
    /// someone types in.
    @objc private func hovers(_ gesture: UIHoverGestureRecognizer) {
        let isNear = gesture.state == .began || gesture.state == .changed
        // The pointer of a mouse has no height above the paper.
        guard isNear ? gesture.zOffset > 0 : true else { return }
        mapView?.hover(at: isNear ? gesture.location(in: self) : nil)
        if isNear {
            lastPen = .now
            hands?.penIsNear()
        }
        guard textView != nil || mapView?.typingFrame != nil else { return }
        passing?.cancel()
        textView?.letsPass = true
        mapView?.letsPass = true
        // It is on the paper now, or it went away.
        passing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            self?.textView?.letsPass = false
            self?.mapView?.letsPass = false
        }
    }

    private func typeIn(_ item: PageItem?, typing: TypingState?, accent: UIColor) {
        if let old = textView, shownTyping?.id != typing?.id {
            // Without a field of the page it does not end the new typing.
            textView = nil
            model.undoTyping = nil
            old.leaveQuietly()
        }
        shownTyping = typing
        guard let typing, let item, let text = item.text else { return }
        if textView == nil {
            let paper = TypedLook(
                scale: scale, colour: item.wordColour(on: look.tint), width: item.wordsWidth, folder: model.folder.url,
                pixels: max(traitCollection.displayScale, 1)
            )
            let view = ItemTextView(text, look: paper, cursor: typing.start)
            if let note = item.noteTint { view.backgroundColor = note.color }
            let id = typing.id, itemID = item.id
            view.onChange = { [weak self] words in
                guard let self, model.typing?.id == id else { return }
                model.typed(words)
            }
            view.onEnd = { [weak self] in
                guard let self, model.typing?.id == id else { return }
                model.endTyping()
            }
            view.onFocusLost = { [weak self, weak view] in
                Task {
                    guard let self, let view, self.textView === view, self.model.typing?.id == id, !view.isFirstResponder else { return }
                    if !view.resumeEditing(afterFocusMovedTo: self.canvas) { self.model.endTyping() }
                }
            }
            view.onFormula = { [weak self] old, place in
                guard let model = self?.model, model.typing?.id == id, let item = model.item(itemID) else { return }
                model.wish = .formulaInWords(item, place, old: old)
            }
            view.onPasteMarkdown = { [weak self] answer, words in
                guard let self else { return TypedText(plain: MarkdownText.normalized(words)) }
                return await self.model.typedMarkdown(answer, source: words)
            }
            addSubview(view)
            textView = view
            model.undoTyping = { [weak self, weak view] isRedo in
                guard self?.model.typing?.id == id else { return }
                if isRedo { view?.redoTyping() } else { view?.undoTyping() }
            }
            Task { [weak self, weak view] in
                guard let view else { return }
                await view.window?.menuIsGone()
                if self?.textView === view, self?.model.typing?.id == id, view.window != nil { view.becomeFirstResponder() }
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
        if touchPreview(at: gesture.location(in: self)) { return }
        model.leaveAsked()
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
        model.liveType?.leave()
        if tapMore(at: gesture.location(in: self)) { return }
        guard let item = item(at: gesture.location(in: self)) else {
            model.stopChoosing()
            if let word = word(at: gesture.location(in: self)) {
                onWord?(word)
            } else if let highlight = highlight(at: gesture.location(in: self)) { onPiece?(model.piece(of: highlight)) }
            return
        }
        choose(item)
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
        framed = rect
        layoutOutline()
    }

    private func layoutOutline() {
        outline.isHidden = framed == nil
        guard let rect = framed else { return }
        outline.frame = CGRect(
            x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale
        ).insetBy(dx: -5, dy: -5)
    }

    // MARK: The small preview

    func show(preview new: DocumentPages.PreviewLook?, accent: UIColor) {
        guard let new, new.shown.page == number, scale > 0 else {
            guard let old = previewView else { return }
            previewView = nil
            if model.preview.shown == nil { model.preview.hit = nil }
            UIView.animate(withDuration: 0.12) { old.alpha = 0 } completion: { _ in old.removeFromSuperview() }
            return
        }
        let view = previewView ?? PreviewView(model.preview)
        previewArea = new.shown.area
        view.show(new.shown, area: onScreen(previewArea), in: room, accent: accent, paper: look.tint, canAccept: model.map == nil)
        guard previewView == nil else { return }
        previewView = view
        addSubview(view)
        model.preview.hit = { [weak self] in
            guard let self, let previewView else { return nil }
            return previewView.hit(CGPoint(x: $0.x * scale, y: $0.y * scale))
        }
        view.alpha = 0
        UIView.animate(withDuration: 0.15) { view.alpha = 1 }
    }

    /// Formula taps go to the canvas. The dismiss control takes its own taps.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let previewView, previewView.frame.contains(point), canvas.isUserInteractionEnabled else { return super.hitTest(point, with: event) }
        if let close = previewView.hitTest(convert(point, to: previewView), with: event) { return close }
        return canvas.hitTest(convert(point, to: canvas), with: event) ?? super.hitTest(point, with: event)
    }

    /// What is seen of this page.
    private var room: CGRect {
        var above = superview
        while let view = above, !(view is UIScrollView) { above = view.superview }
        guard let scroll = above as? UIScrollView else { return bounds }
        let seen = scroll.convert(scroll.bounds.inset(by: scroll.adjustedContentInset), to: self).intersection(bounds)
        return seen.isNull ? bounds : seen
    }

    /// The pencil or a finger touched the small preview.
    private func touchPreview(at place: CGPoint) -> Bool {
        model.mode == .write && scale > 0 && model.preview.touch(at: onPaper(place), on: number)
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        model.comesToFront()
        model.endTyping()
        model.map?.endNaming()
        model.stopChoosing()
        model.leaveAsked()
        model.tools.began(on: canvas)
        let count = canvas.ink.strokes.count
        firstStrokeInWriting = min(firstStrokeInWriting ?? count, count)
        model.preview.penCameDown()
        model.map?.pen.touched()
        lastPen = .now
        hands?.penCameDown()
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
        if adjustWriting() { model.record(canvas.ink, for: key) }
        showWritingGuides()
        model.preview.penWentUp()
        model.map?.pen.touched()
        lastPen = .now
        if !model.hasWritten { model.hasWritten = true }
        model.contentChanged(on: number)
        // On a map its boxes turn into type instead.
        if model.map == nil { model.liveType?.wrote(on: number) }
        onWritingEnd?()
    }

    private func adjustWriting() -> Bool {
        guard model.map == nil, model.alignsLetters || model.index.fixesLetterShapes == true else {
            firstStrokeInWriting = nil
            return false
        }
        guard let start = firstStrokeInWriting else { return false }
        let original = canvas.ink, oldStrokes = original.strokes
        if start == oldStrokes.count {
            // PencilKit can commit the stroke after didEndUsingTool.
            // DrawingDidChange will run the same adjustment when it arrives.
            return false
        }
        firstStrokeInWriting = nil
        guard start < oldStrokes.count else { return false }
        var strokes = oldStrokes
        let new = start..<strokes.count
        if model.index.fixesLetterShapes == true {
            for index in new { strokes[index] = WritingSmoother.corrected(strokes[index]) }
        }
        if model.alignsLetters {
            let touched = new.filter { strokes.indices.contains($0) && strokes[$0].ink.inkType != .marker }
            let newInk = Set(touched)
            var handled = Set<Int>()
            for index in touched where !handled.contains(index) {
                guard let alignment = WritingGuide.alignment(in: strokes, around: index, adjusting: newInk),
                      WritingGuide.shouldApply(alignment),
                      WritingGuide.fits(alignment, in: strokes, paper: paper) else { continue }
                handled.formUnion(alignment.indices)
                for moved in alignment.indices {
                    strokes[moved] = strokes[moved].moved(by: alignment.movement(for: moved))
                }
            }
        }
        let corrected = PKDrawing(strokes: strokes)
        guard corrected != original else { return false }
        isAdjustingInk = true
        canvas.ink = corrected
        isAdjustingInk = false
        return true
    }

    /// The eraser. Its paper takes away the ink, and only that.
    private func rub(_ rubber: Rubber?, isEnd: Bool) {
        if inkBefore == nil, rubber != nil { inkBefore = model.drawing(for: key) }
        guard isEnd else { return }
        guard let rubber, let before = inkBefore else {
            inkBefore = nil
            return
        }
        inkBefore = nil
        Task { [weak self] in
            // First the paper has to be done with it.
            repeat { try? await Task.sleep(for: .milliseconds(90)) } while self?.isWriting == true
            guard let self else { return }
            model.rubOut(rubber, on: number, tookInk: model.drawing(for: key) != before)
        }
    }

    /// On a map its own pen finds out what a line was meant to do.
    /// What would be gone if the pen went up now, in the places of the canvas.
    private func doomed(by scribble: Scribble, _ ink: [PKStroke]) -> [Doomed] {
        if let pen = model.map?.pen { return pen.doomed(by: scribble, ink) }
        guard ink.isEmpty else { return ink.map { .area($0.renderBounds) } }
        let there = canvas.toPage, back = there.inverted()
        return model.below(scribble.moved(by: there), on: number).map { .area($0.applying(back)) }
    }

    private func fulfil(_ wish: PenWish) -> Bool {
        guard model.map == nil else { return true }
        if case .tap(let dot) = wish { return touched(dot) }
        guard case .crossOut(let line, let scribble, let gone) = wish else { return false }
        return model.crossOut(line, scribble, gone, on: key)
    }

    /// The pencil touched typed words, to change them. When more follows at
    /// once it was the dot of a letter.
    /// - Returns: `false` for a dot that stays.
    private func touched(_ dot: PKStroke) -> Bool {
        let place = CGPoint(x: dot.renderBounds.midX, y: dot.renderBounds.midY)
        if model.mode == .write, model.preview.covers(place, on: number) {
            let mark = dot.mark, ink = model.drawing(for: key)
            model.set(PKDrawing(strokes: ink.strokes.filter { $0.mark != mark }), items: model.items(on: number), on: key, isStep: false)
            return model.preview.touch(at: place, on: number)
        }
        guard model.mode == .write, let item = model.items(on: number).last(where: { $0.rect.contains(place) }) else { return false }
        let isFormula = if case .formula = item.content { true } else { false }
        guard item.writing != nil || isFormula else { return false }
        // The dot of an "i" beside it, for example.
        let time = dot.path.creationDate, near = dot.renderBounds.insetBy(dx: -60, dy: -60)
        guard !model.drawing(for: key).strokes.contains(where: {
            $0.mark != dot.mark && $0.renderBounds.intersects(near) && time.timeIntervalSince($0.path.creationDate).magnitude < 2.5
        }) else { return false }
        let end = lastPen
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, lastPen == end, !isWriting, model.item(item.id) == item else { return }
            if model.reopen(item, without: dot) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else if isFormula {
                // It was typed, so there is no writing behind it.
                let mark = dot.mark, ink = model.drawing(for: key)
                model.set(PKDrawing(strokes: ink.strokes.filter { $0.mark != mark }), items: model.items(on: number), on: key, isStep: false)
                model.wish = .formula(PageSpot(page: number, point: item.rect.origin), item: item)
            }
        }
        return true
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        // Ink that a finger carries is not on the canvas, but it is not gone.
        guard !isLoading, carried?.ink == nil else { return }
        if isAdjustingInk { return }
        if before != nil { showLateInk() }
        let adjustedAfterLift = !isWriting && firstStrokeInWriting != nil && adjustWriting()
        let ink = canvas.ink
        model.record(ink, for: key)
        if adjustedAfterLift {
            showWritingGuides()
            model.liveType?.wrote(on: number)
        }
        if model.index.showsWritingGuides == true, isWriting, let start = firstStrokeInWriting,
           ink.strokes.count > start, let latest = ink.strokes.last {
            showLiveWritingGuide(for: latest)
        }
        model.map?.pen.inkChanged()
        loadFarInk(after: 2.5)
    }
}

extension PageView: UIGestureRecognizerDelegate {
    /// Only where there is something to choose, or to leave.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if touch.view is UIControl { return false }
        if isTyping(at: touch) { return false }
        let place = touch.location(in: self), item = item(at: place)
        if gesture === press {
            // A finger that draws, the lasso and a pencil have their own use
            // for a long touch.
            guard item == nil, model.mode != .test, model.typing == nil else { return false }
            return model.mode == .read || (touch.type != .pencil && !model.tools.allowsFinger)
        }
        if let mapView, let map = model.map {
            // The hand that lies on the paper to write means nothing.
            guard model.mode == .write else { return mapView.wantsTap(at: place) }
            return map.pen.isResting && !MapView.isPalm(touch)
                && (item != nil || isInUse || mapView.wantsTap(at: place))
        }
        return switch model.mode {
        case .write:
            item != nil || isInUse || word(at: place) != nil || highlight(at: place) != nil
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
        // The page must not scroll while a finger selects words, and a thing in
        // the hand is not tapped too.
        !(gesture === press && other is UIPanGestureRecognizer) && !(other is GripRecognizer)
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
        accessibilityLabel = L("Side page \(number)")
        accessibilityIdentifier = "subjects.mark.\(number)"
    }
}
