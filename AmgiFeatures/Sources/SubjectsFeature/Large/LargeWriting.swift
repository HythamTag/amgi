//
//  LargeWriting.swift
//  SubjectsFeature
//

import Handwriting
import Observation
import PencilKit
import SwiftUI
import Theme
import UI
import UIKit

/// Writing in large below the pages, for small formulas on a full slide.
@Observable @MainActor
final class LargeWriting {
    private(set) var spot: LargeSpot
    @ObservationIgnored private weak var model: DocumentModel?

    init(model: DocumentModel) {
        self.model = model
        let page = min(model.currentPage, max(model.pageCount - 1, 0)), paper = Self.paper(of: page, in: model.layout)
        let middle = model.middle?().flatMap { $0.page == page ? $0.point : nil } ?? CGPoint(x: paper.width / 2, y: paper.height / 2)
        // Until the panel says how large it is.
        spot = LargeSpot(page: page, middle: middle, size: CGSize(width: 340, height: 48), in: paper, isBoard: model.isBoard)
    }

    var paper: CGSize {
        guard let pages = model?.layout.pages, pages.indices.contains(spot.page) else { return .zero }
        return Self.paper(of: spot.page, in: model?.layout)
    }

    /// The slide and what is on its right. This paper starts at the slide.
    private static func paper(of page: Int, in layout: PaperLayout?) -> CGSize {
        guard let paper = layout?.paper(of: page) else { return .zero }
        return CGSize(width: paper.maxX, height: paper.maxY)
    }

    var isAtEnd: Bool { spot.isAtEnd(in: paper) }

    /// - Parameters:
    ///   - size: of the panel on screen.
    ///   - scale: points on screen for one point on the page above.
    func resize(to size: CGSize, scale: CGFloat) {
        guard scale > 0 else { return }
        let large = scale * LargeSpot.zoom
        spot.resize(to: CGSize(width: size.width / large, height: size.height / large), in: paper)
    }

    func move(to corner: CGPoint) { spot.move(to: corner, in: paper) }
    func follow(_ line: CGRect) { spot.follow(line, in: paper) }
    func goOn() { spot.goOn(in: paper) }
    func goBack() { spot.goBack(in: paper) }
    func nextLine() { spot.nextLine(in: paper) }

    func write(_ ink: PKDrawing) {
        guard let model else { return }
        let key = model.key(of: spot.page)
        model.record(ink, for: key)
        model.showInk?(key, ink)
    }

    /// The pen is up: long pages grow now.
    func wrote() {
        model?.contentChanged(on: spot.page)
        model?.liveType?.wrote(on: spot.page)
    }
}

extension DocumentModel {
    func toggleLarge() {
        guard large == nil, pageCount > 0 else { return large = nil }
        if mode != .write { setMode(.write) }
        draft?.save()
        draft = nil
        large = LargeWriting(model: self)
    }
}

/// The panel with the piece of the page.
struct LargeWritingPanel: View {
    static let height: CGFloat = 190

    let model: DocumentModel
    let large: LargeWriting

    @Environment(\.palette) private var palette

    var body: some View {
        LargeCanvas(model: model, large: large, spot: large.spot, paper: large.paper, round: model.round, accent: palette.accent)
            .frame(height: Self.height)
            .overlay(alignment: .topTrailing) { buttons }
            .overlay(alignment: .bottomTrailing) {
                Text(large.isAtEnd ? L("The page ends here") : L("Write here and it moves on"))
                    .amgiFont(.micro)
                    .foregroundStyle(palette.accent)
                    .padding(AmgiSpacing.sm)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .top) { Divider() }
            .overlay(alignment: .bottom) { Divider() }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Write in Large"))
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            button(L("Back"), "chevron.left", "large.back") { large.goBack() }
                .disabled(large.spot.rect.minX <= 0)
            button(L("Go On"), "chevron.right", "large.on") { large.goOn() }
                .disabled(large.isAtEnd)
            button(L("Next Line"), "arrow.turn.down.left", "large.line") { large.nextLine() }
            Button(L("Done")) { model.toggleLarge() }
                .fontWeight(.semibold)
                .padding(.horizontal, AmgiSpacing.md)
                .frame(minHeight: 44)
                .accessibilityIdentifier("large.done")
        }
        .amgiMaterial(.regular, in: .capsule)
        .padding(AmgiSpacing.sm)
    }

    private func button(_ title: String, _ symbol: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .labelStyle(.iconOnly)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .accessibilityIdentifier(name)
    }
}

private struct LargeCanvas: UIViewRepresentable {
    let model: DocumentModel
    let large: LargeWriting
    let spot: LargeSpot
    let paper: CGSize
    /// The ink is another one when an older version came back.
    let round: Int
    let accent: Color

    func makeUIView(context: Context) -> LargeCanvasView { LargeCanvasView(model: model, large: large) }

    func updateUIView(_ view: LargeCanvasView, context: Context) {
        view.zone.backgroundColor = UIColor(accent).withAlphaComponent(0.12)
        view.show(spot, paper: paper)
    }
}

/// The whole page as a canvas, but only the piece in large is in sight.
final class LargeCanvasView: UIView, PKCanvasViewDelegate {
    private let canvas = PaperCanvasView()
    /// What is printed there. It scrolls along below the ink.
    private let back = UIImageView()
    fileprivate let zone = UIView()
    private let model: DocumentModel
    private let large: LargeWriting
    private var spot: LargeSpot
    private var paper = CGSize.zero
    private var region = CGRect.null
    private var isLoading = true
    private var isOwn = false
    private var loading: Task<Void, Never>?
    private var following: Task<Void, Never>?

    private var scale: CGFloat { bounds.width / max(spot.rect.width, 1) }

    fileprivate init(model: DocumentModel, large: LargeWriting) {
        self.model = model
        self.large = large
        spot = large.spot
        super.init(frame: .zero)
        clipsToBounds = true
        for view in [back, zone] {
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        canvas.isScrollEnabled = false
        canvas.accessibilityIdentifier = "large.paper"
        addSubview(canvas)
        canvas.delegate = self
        load()
        canvas.onWindowChange = { [weak self] in
            guard let self, canvas.window != nil else { return }
            self.model.tools.activate(canvas)
        }
        model.tools.attach(canvas)
        model.inkChanged = { [weak self] key, ink in self?.changed(key, ink) }
        canvas.onWish = { [weak self] in self?.fulfil($0) ?? true }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func load() {
        isLoading = true
        canvas.load(model.drawing(for: model.key(of: large.spot.page)))
        isLoading = false
        let look = model.look(of: spot.page)
        backgroundColor = look.tint.color
        canvas.isOnDarkPaper = look.tint.isDark
    }

    private func fulfil(_ wish: PenWish) -> Bool {
        guard model.map == nil else { return true }
        guard case .crossOut(let line, let scribble, let gone) = wish else { return false }
        return model.crossOut(line, scribble, gone, on: model.key(of: large.spot.page))
    }

    /// Someone wrote on the page itself.
    private func changed(_ key: InkKey, _ ink: PKDrawing) {
        guard !isOwn, key == model.key(of: large.spot.page), ink != canvas.drawing else { return }
        isLoading = true
        canvas.drawing = ink
        isLoading = false
    }

    // MARK: Place

    fileprivate func show(_ new: LargeSpot, paper: CGSize) {
        let isFar = abs(new.rect.minY - spot.rect.minY) > 1 || new.rect.size != spot.rect.size
        guard new != spot || paper != self.paper else { return }
        spot = new
        self.paper = paper
        place(isAnimated: !isFar)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, canvas.frame != bounds else { return }
        canvas.frame = bounds
        // Not while SwiftUI is still updating this view.
        Task { [large, model, size = bounds.size] in large.resize(to: size, scale: model.usualScale(width: size.width)) }
        place(isAnimated: false)
    }

    private func place(isAnimated: Bool) {
        guard bounds.width > 0, paper.width > 0, !model.tools.isWriting(on: canvas) else { return }
        canvas.setPaper(size: paper, scale: scale)
        let corner = CGPoint(x: spot.rect.minX * scale, y: spot.rect.minY * scale)
        canvas.setContentOffset(corner, animated: isAnimated && window != nil)
        zone.frame = CGRect(x: bounds.width * (1 - LargeSpot.zone), y: 0, width: bounds.width * LargeSpot.zone, height: bounds.height)
        zone.isHidden = spot.isAtEnd(in: paper)
        follow()
        loadBack()
    }

    private func follow() {
        guard !region.isNull else { return back.isHidden = true }
        back.isHidden = false
        let offset = canvas.contentOffset
        back.frame = CGRect(
            x: region.minX * scale - offset.x, y: region.minY * scale - offset.y, width: region.width * scale, height: region.height * scale
        )
    }

    /// Some more than is in sight, so that it is there before it is needed.
    private func loadBack() {
        guard region.isNull || !region.contains(spot.rect.intersection(CGRect(origin: .zero, size: paper))) else { return }
        let wanted = spot.rect.insetBy(dx: -spot.rect.width, dy: -spot.rect.height).intersection(CGRect(origin: .zero, size: paper))
        guard !wanted.isNull, wanted.width > 1, wanted.height > 1 else { return }
        let pixels = min(wanted.width * scale * max(traitCollection.displayScale, 1), 4000)
        loading?.cancel()
        loading = Task { [weak self, renderer = model.renderer, look = model.fullLook(of: spot.page)] in
            let picture = await renderer.image(of: look, region: wanted, pixels: pixels)
            guard !Task.isCancelled, let self, let picture else { return }
            back.image = picture
            region = wanted
            follow()
        }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { follow() }

    // MARK: Writing

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        following?.cancel()
        model.endTyping()
        model.tools.began(on: canvas)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        model.tools.ended()
        // The stroke is in the drawing a moment later. And someone who only
        // puts the dot on an i goes on at once.
        following?.cancel()
        following = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self else { return }
            large.wrote()
            // An eraser and a loop leave nothing to follow.
            guard canvas.tool is PKInkingTool, let line = canvas.drawing.strokes.last?.renderBounds else { return }
            large.follow(line)
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isLoading else { return }
        isOwn = true
        large.write(canvas.drawing)
        isOwn = false
    }
}

extension DocumentModel {
    /// Points on screen for one point on a page without a zoom.
    func usualScale(width: CGFloat) -> CGFloat { width / PaperLayout.screenWidth }
}
