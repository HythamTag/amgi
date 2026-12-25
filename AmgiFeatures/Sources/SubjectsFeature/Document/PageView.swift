//
//  PageView.swift
//  SubjectsFeature
//

import AppShared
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
    private(set) var isWriting = false
    private(set) var showsInk = false
    var onWritingEnd: (() -> Void)?
    var onOpen: ((Derivation) -> Void)?

    private let model: DocumentModel
    private let slideView = UIImageView()
    /// The visible part of the slide, when the zoom asks for more than the
    /// picture of the whole slide has.
    private let detailView = UIImageView()
    private let edge = UIView()
    private let outline = UIView()
    private var marks: [MarkButton] = []
    private var covers: [CoverButton] = []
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
        super.init(frame: .zero)
        clipsToBounds = true
        edge.backgroundColor = .separator
        outline.isHidden = true
        outline.layer.borderWidth = 2
        outline.layer.cornerRadius = 6
        for view in [slideView, detailView, edge, outline] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        canvas.isScrollEnabled = false
        canvas.accessibilityIdentifier = "subjects.page.\(number + 1)"
        canvas.accessibilityLabel = L("Page \(number + 1)")
        addSubview(canvas)
        canvas.delegate = self
        canvas.load(model.drawing(for: key))
        isLoading = false
        colourPaper()
        model.tools.attach(canvas)
    }

    /// Another paper below the same ink.
    func show(_ new: PageLook) {
        guard new != look else { return }
        look = new
        colourPaper()
        dropDetail()
        if scale > 0 { loadSlide() }
    }

    private func colourPaper() {
        backgroundColor = look.tint.color
        canvas.isOnDarkPaper = look.tint.isDark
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
        slideView.frame = CGRect(x: 0, y: 0, width: slide.width * scale, height: slide.height * scale)
        edge.frame = CGRect(x: 0, y: slideView.frame.maxY, width: bounds.width, height: 1)
        edge.isHidden = bounds.height <= slideView.frame.maxY + 1
        // The zoom of a canvas without a size would be lost.
        if canvas.frame.isEmpty {
            canvas.frame = CGRect(x: 0, y: 0, width: min(bounds.width, 100), height: min(bounds.height, 100))
        }
        canvas.setPaper(size: CGSize(width: frame.width / scale, height: frame.height / scale), scale: scale)
        layoutMarks()
        layoutCovers()
        loadSlide()
    }

    /// `visible` is the screen in the coordinates of this page.
    func showInk(visible: CGRect) {
        guard !isWriting else { return }
        canvas.cover(visible: visible)
        showsInk = true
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
        guard pixels > 0, shown?.look != look || abs(pixels - (shown?.pixels ?? 0)) > 1 else { return }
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
        guard wantedPixels > slidePixels * 1.05, scale > 0 else { return dropDetail() }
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
        isWriting = true
        model.tools.isWriting = true
        model.tools.activate(canvas)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        isWriting = false
        model.tools.isWriting = false
        model.writingEnded(on: number)
        onWritingEnd?()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        model.record(canvasView.drawing, for: key)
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
