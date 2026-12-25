//
//  MapBoxView.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// One box on screen.
final class MapBoxView: UIView {
    private struct Look: Equatable {
        var drawing: MapBoxDrawing
        var scale: CGFloat
        var pixels: CGFloat
    }

    let id: UUID
    private let folder: URL
    private var look: Look?
    private let outline = UIView()
    /// Room for the shadow.
    static let edge: CGFloat = 8
    /// About 16 MB for one box.
    private static let maximumPixels: CGFloat = 4_000_000

    init(id: UUID, folder: URL) {
        self.id = id
        self.folder = folder
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "map.box"
        outline.isHidden = true
        outline.isUserInteractionEnabled = false
        addSubview(outline)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// `rect` in the coordinates of `PaperLayout`.
    func place(in rect: CGRect, scale: CGFloat) {
        let area = rect.insetBy(dx: -Self.edge, dy: -Self.edge)
        // Not the frame: while someone drags it, that is somewhere else.
        bounds.size = CGSize(width: area.width * scale, height: area.height * scale)
        center = CGPoint(x: area.midX * scale, y: area.midY * scale)
        outline.frame = bounds.insetBy(dx: Self.edge * scale - 2, dy: Self.edge * scale - 2)
        outline.layer.cornerRadius = MapBoxDrawing.corner * scale + 2
    }

    /// Draws again only when it looks different, not when it only moved.
    func show(_ drawing: MapBoxDrawing, scale: CGFloat) {
        guard scale > 0 else { return }
        let points = drawing.size.size.width * drawing.size.size.height * scale * scale
        let most = (Self.maximumPixels / max(points, 1)).squareRoot()
        let new = Look(drawing: drawing, scale: scale, pixels: min(max(traitCollection.displayScale, 1), most))
        guard new != look else { return }
        look = new
        contentScaleFactor = new.pixels
        accessibilityLabel = drawing.spoken
        setNeedsDisplay()
    }

    func setChosen(_ isChosen: Bool, accent: UIColor) {
        outline.isHidden = !isChosen
        outline.layer.borderWidth = 2.5
        outline.layer.borderColor = accent.cgColor
        if isChosen { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
    }

    override func draw(_ rect: CGRect) {
        guard let look, let context = UIGraphicsGetCurrentContext() else { return }
        context.scaleBy(x: look.scale, y: look.scale)
        context.translateBy(x: Self.edge, y: Self.edge)
        look.drawing.draw(in: context, folder: folder)
    }
}

/// A small round button on the map, 44 points to touch.
final class MapRoundButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min((bounds.width - 44) / 2, 0), dy: min((bounds.height - 44) / 2, 0)).contains(point)
    }

    func show(_ title: String?, symbol: String?, color: UIColor, isFilled: Bool, height: CGFloat) {
        var style = UIButton.Configuration.filled()
        style.cornerStyle = .capsule
        style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: height * 0.2, bottom: 0, trailing: height * 0.2)
        style.baseBackgroundColor = isFilled ? color : .white
        style.baseForegroundColor = isFilled ? .white : color
        style.background.strokeColor = color
        style.background.strokeWidth = 1
        if let title {
            let font = UIFont.monospacedDigitSystemFont(ofSize: height * 0.55, weight: .semibold)
            style.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: font]))
        }
        style.image = symbol.flatMap { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: height * 0.45, weight: .bold)) }
        configuration = style
    }
}

/// The name of a box while someone types it.
final class MapNameField: UITextField {
    /// Tab: this one is done, and one below it comes next.
    var onTab: (() -> Void)?

    override var keyCommands: [UIKeyCommand]? {
        let tab = UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(tabbed))
        tab.wantsPriorityOverSystemBehavior = true
        return [tab]
    }

    @objc private func tabbed() { onTab?() }

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.insetBy(dx: bounds.height * 0.25, dy: 0) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
}
