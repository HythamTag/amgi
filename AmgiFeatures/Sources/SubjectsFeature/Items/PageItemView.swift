//
//  PageItemView.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme
import UIKit

/// One item on a page on screen.
///
/// This container never overrides `draw(_:)` itself, so tall items do not
/// allocate a giant backing store on the parent layer.
final class PageItemView: UIView {
    private struct Look: Equatable {
        var item: PageItem
        var paper: PaperTint
        var scale: CGFloat
        var pixels: CGFloat
    }

    private(set) var item: PageItem
    private let folder: URL
    private var look: Look?
    /// Normal items draw into a single capped canvas; tall typed text draws only visible chunks.
    private var canvasView: ItemCanvasView?
    private var chunkedView: ChunkedTextItemView?
    private var lastVisible: CGRect?
    /// Room for the shadow of a sticky note.
    static let edge: CGFloat = 6
    /// About 16 MB for one item.
    static let maximumPixels: CGFloat = 4_000_000
    /// Taller than this, typed words are drawn in viewport-windowed chunks.
    private static let chunkedHeight: CGFloat = 900

    init(item: PageItem, folder: URL) {
        self.item = item
        self.folder = folder
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "subjects.item"
        setChunked(shouldChunk(item))
        NotificationCenter.default.addObserver(self, selector: #selector(drawAgain), name: FormulaRepair.done, object: nil)
    }

    /// Tall typed words get viewport-windowed chunks; one huge layer would hold up the page.
    private func shouldChunk(_ item: PageItem) -> Bool {
        guard case .text = item.content else { return false }
        return item.rect.height > Self.chunkedHeight && item.text?.lines.isEmpty == false
    }

    private func setChunked(_ isOn: Bool) {
        if isOn {
            canvasView?.removeFromSuperview()
            canvasView = nil
            guard chunkedView == nil else { return }
            let view = ChunkedTextItemView(folder: folder)
            view.frame = bounds
            addSubview(view)
            chunkedView = view
        } else {
            chunkedView?.removeFromSuperview()
            chunkedView = nil
            guard canvasView == nil else { return }
            let view = ItemCanvasView(folder: folder)
            view.frame = bounds
            addSubview(view)
            canvasView = view
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvasView?.frame = bounds
        chunkedView?.frame = bounds
    }

    @objc private func drawAgain() {
        if let chunkedView { chunkedView.forgetPictures() } else { canvasView?.setNeedsDisplay() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Draws again only when it looks different, not when it only moved.
    func show(_ item: PageItem, on paper: PaperTint, scale: CGFloat, visible: CGRect? = nil) {
        self.item = item
        if let visible { lastVisible = visible }
        guard scale > 0 else { return }
        let area = item.shownRect.insetBy(dx: -Self.edge, dy: -Self.edge)
        frame = CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
        let most = (Self.maximumPixels / max(frame.width * frame.height, 1)).squareRoot()
        let pixels = min(max(traitCollection.displayScale, 1), most)
        var still = item
        still.rect.origin = .zero
        let new = Look(item: still, paper: paper, scale: scale, pixels: pixels)
        let changed = new != look
        if changed {
            let itemChanged = look?.item != new.item
            look = new
            if itemChanged { accessibilityLabel = item.spoken }
            setChunked(shouldChunk(still))
            if let chunkedView {
                chunkedView.frame = bounds
                if let text = still.text {
                    chunkedView.show(
                        text: text, item: still, paper: paper, scale: scale,
                        displayScale: max(traitCollection.displayScale, 1),
                        visible: localVisible(lastVisible)
                    )
                }
            } else if let canvasView {
                canvasView.frame = bounds
                canvasView.show(item: still, paper: paper, scale: scale, pixels: pixels)
            }
        } else if let chunkedView, let visible {
            chunkedView.show(visible: localVisible(visible))
        }
    }

    /// Updates which chunks of a tall text item are mounted as the page scrolls.
    func show(visible: CGRect) {
        lastVisible = visible
        chunkedView?.show(visible: localVisible(visible))
    }

    private func localVisible(_ pageVisible: CGRect?) -> CGRect? {
        pageVisible.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
    }
}

/// Draws a normal-sized item with `ItemArtist`.
private final class ItemCanvasView: UIView {
    private let folder: URL
    private var item: PageItem?
    private var paper = PaperTint.white
    private var scale: CGFloat = 1

    init(folder: URL) {
        self.folder = folder
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(item: PageItem, paper: PaperTint, scale: CGFloat, pixels: CGFloat) {
        self.item = item
        self.paper = paper
        self.scale = scale
        contentScaleFactor = pixels
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let item, let context = UIGraphicsGetCurrentContext() else { return }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: PageItemView.edge, y: PageItemView.edge)
        ItemArtist(item: item, folder: folder, paper: paper).draw(in: context)
    }
}

/// Typed words that are taller than a screen, drawn on the main actor only for
/// the chunks near the viewport. Keeps memory bounded and avoids background-thread
/// UIKit/TextKit drawing.
private final class ChunkedTextItemView: UIView {
    private final class Chunk {
        let slice: TypedText
        let signs: [String]
        let y: CGFloat
        let height: CGFloat
        var attributed: NSAttributedString?

        init(slice: TypedText, signs: [String], y: CGFloat, height: CGFloat) {
            self.slice = slice
            self.signs = signs
            self.y = y
            self.height = height
        }
    }

    private final class TileView: UIView {
        private var attributed: NSAttributedString?
        private var scale: CGFloat = 1
        private var width: CGFloat = 1
        private var chunkHeight: CGFloat = 1

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isOpaque = false
            contentMode = .redraw
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        func show(attributed: NSAttributedString, scale: CGFloat, width: CGFloat, height: CGFloat, pixels: CGFloat) {
            self.attributed = attributed
            self.scale = scale
            self.width = width
            chunkHeight = height
            contentScaleFactor = pixels
            setNeedsDisplay()
        }

        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext(), let attributed else { return }
            context.scaleBy(x: scale, y: scale)
            attributed.draw(
                with: CGRect(x: PageItemView.edge + PageItem.padding, y: 0, width: width, height: chunkHeight + 1),
                options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
            )
        }
    }

    private struct Signature: Equatable {
        let text: TypedText
        let colour: UIColor
        let width: CGFloat

        static func == (a: Signature, b: Signature) -> Bool {
            a.text == b.text && a.colour == b.colour && abs(a.width - b.width) < 0.01
        }
    }

    private let folder: URL
    private var signature: Signature?
    private var chunks: [Chunk] = []
    private var tiles: [Int: TileView] = [:]
    private var scale: CGFloat = 1
    private var displayScale: CGFloat = 2
    private var colour = UIColor.black
    private var width: CGFloat = 1
    private var visible: CGRect?
    private var mountedBand: ClosedRange<CGFloat>?

    /// About 6 MB per tile at most.
    private static let maximumTilePixels: CGFloat = 1_500_000

    init(folder: URL) {
        self.folder = folder
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(text: TypedText, item: PageItem, paper: PaperTint, scale: CGFloat, displayScale: CGFloat, visible: CGRect?) {
        let colour = item.wordColour(on: paper), width = max(item.wordsWidth, 1)
        let new = Signature(text: text, colour: colour, width: width)
        self.displayScale = min(max(displayScale, 1), 2)
        if let visible { self.visible = visible }
        if new != signature {
            signature = new
            self.colour = colour
            self.width = width
            self.scale = scale
            chunks = makeChunks(text: text, width: width)
            removeAllTiles()
            mountedBand = nil
            updateVisibleTiles(forceRedraw: true)
        } else if abs(self.scale - scale) > 0.001 {
            self.scale = scale
            mountedBand = nil
            updateVisibleTiles(forceRedraw: true)
        } else if visible != nil {
            updateVisibleTiles(forceRedraw: false)
        }
    }

    func show(visible: CGRect?) {
        self.visible = visible
        updateVisibleTiles(forceRedraw: false)
    }

    /// A formula was repaired, so the pictures in the chunks are new.
    func forgetPictures() {
        for chunk in chunks { chunk.attributed = nil }
        updateVisibleTiles(forceRedraw: true)
    }

    private func removeAllTiles() {
        for view in tiles.values { view.removeFromSuperview() }
        tiles.removeAll(keepingCapacity: true)
    }

    private func updateVisibleTiles(forceRedraw: Bool) {
        guard scale > 0, !chunks.isEmpty else { return }
        let band = wantedBand()
        if !forceRedraw, let mountedBand, band.lowerBound >= mountedBand.lowerBound, band.upperBound <= mountedBand.upperBound {
            return
        }
        let margin: CGFloat = 350
        let padded = (band.lowerBound - margin)...(band.upperBound + margin)
        mountedBand = padded
        var wanted: Set<Int> = []
        for (index, chunk) in chunks.enumerated() where chunk.y + chunk.height >= padded.lowerBound && chunk.y <= padded.upperBound {
            wanted.insert(index)
        }
        for (index, tile) in tiles where !wanted.contains(index) {
            tile.removeFromSuperview()
            tiles.removeValue(forKey: index)
            chunks[index].attributed = nil
        }
        let tileWidth = bounds.width > 0 ? bounds.width : (width + 2 * (PageItemView.edge + PageItem.padding)) * scale
        for index in wanted.sorted() {
            let chunk = chunks[index]
            let tileFrame = CGRect(
                x: 0,
                y: (PageItemView.edge + PageItem.padding + chunk.y) * scale,
                width: tileWidth,
                height: (chunk.height + 2) * scale
            )
            let isNew = tiles[index] == nil
            let tile = tiles[index] ?? TileView(frame: tileFrame)
            if isNew {
                addSubview(tile)
                tiles[index] = tile
            } else if tile.frame != tileFrame {
                tile.frame = tileFrame
            }
            guard isNew || forceRedraw else { continue }
            let attributed = chunk.attributed ?? buildAttributed(for: chunk)
            chunk.attributed = attributed
            let most = (Self.maximumTilePixels / max(tileFrame.width * tileFrame.height, 1)).squareRoot()
            let pixels = min(displayScale, most)
            tile.show(attributed: attributed, scale: scale, width: width, height: chunk.height, pixels: pixels)
        }
    }

    private func wantedBand() -> ClosedRange<CGFloat> {
        guard let visible, !visible.isNull else { return 0...2400 }
        let offset = PageItemView.edge + PageItem.padding
        let top = visible.minY / scale - offset
        let bottom = visible.maxY / scale - offset
        let buffer = max((visible.height / scale) * 0.75, 600)
        return (top - buffer)...(bottom + buffer)
    }

    private func buildAttributed(for chunk: Chunk) -> NSAttributedString {
        let look = TypedLook(colour: colour, width: width, folder: folder, pixels: scale > 4 ? 8 : 4)
        return Self.filled(chunk.slice).attributed(look, signs: chunk.signs)
    }

    private func makeChunks(text: TypedText, width: CGFloat) -> [Chunk] {
        let lines = text.lines
        guard !lines.isEmpty else { return [] }
        let allSigns = text.signs
        var result: [Chunk] = [], y: CGFloat = 0, index = 0
        while index < lines.count {
            var end = index, characters = 0
            while end < lines.count, end - index < 16, characters < 1200 || end == index {
                characters += lines[end].length + 1
                end += 1
            }
            var slice = TypedText(lines: Array(lines[index..<end]), font: text.font, size: text.size)
            slice.side = text.side
            let chunkSigns = Array(allSigns[index..<end])
            let height = max(measureHeight(of: slice, signs: chunkSigns, width: width), 1)
            result.append(Chunk(slice: slice, signs: chunkSigns, y: y, height: height))
            y += height
            index = end
        }
        return result
    }

    /// Empty lines take a space so layout height and drawn line positions stay identical.
    private static func filled(_ text: TypedText) -> TypedText {
        var filled = text
        if filled.lines.isEmpty { filled.lines = [TypedText.Line()] }
        for number in filled.lines.indices where filled.lines[number].length == 0 {
            filled.lines[number].parts = [TypedText.Stretch(text: " ")]
        }
        return filled
    }

    private func measureHeight(of text: TypedText, signs: [String], width: CGFloat) -> CGFloat {
        Self.filled(text.with(.left)).attributed(TypedLook(width: width), signs: signs).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).height.rounded(.up)
    }
}

extension PageItem {
    /// For VoiceOver.
    var spoken: String {
        switch content {
        case .text(let text): text.plain
        case .note(let text): L("Sticky note: \(text.plain)")
        case .formula(let tex, _): L("Formula: \(tex)")
        case .picture(_, let source?): L("Piece of \(source.name), page \(source.pageName)")
        case .picture: L("Picture")
        }
    }
}
