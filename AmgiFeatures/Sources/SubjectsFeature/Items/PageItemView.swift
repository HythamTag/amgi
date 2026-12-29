//
//  PageItemView.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// One item on a page on screen.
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
    /// Room for the shadow of a sticky note.
    private static let edge: CGFloat = 6
    /// About 16 MB for one item.
    private static let maximumPixels: CGFloat = 4_000_000

    init(item: PageItem, folder: URL) {
        self.item = item
        self.folder = folder
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "subjects.item"
        NotificationCenter.default.addObserver(self, selector: #selector(drawAgain), name: FormulaRepair.done, object: nil)
    }

    @objc private func drawAgain() { setNeedsDisplay() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Draws again only when it looks different, not when it only moved.
    func show(_ item: PageItem, on paper: PaperTint, scale: CGFloat) {
        self.item = item
        guard scale > 0 else { return }
        let area = item.shownRect.insetBy(dx: -Self.edge, dy: -Self.edge)
        frame = CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
        let most = (Self.maximumPixels / max(frame.width * frame.height, 1)).squareRoot()
        let pixels = min(max(traitCollection.displayScale, 1), most)
        var still = item
        still.rect.origin = .zero
        let new = Look(item: still, paper: paper, scale: scale, pixels: pixels)
        guard new != look else { return }
        look = new
        contentScaleFactor = pixels
        accessibilityLabel = item.spoken
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let look, let context = UIGraphicsGetCurrentContext() else { return }
        context.scaleBy(x: look.scale, y: look.scale)
        context.translateBy(x: Self.edge, y: Self.edge)
        ItemArtist(item: look.item, folder: folder, paper: look.paper).draw(in: context)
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
