//
//  MapBoxView.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// One box on screen.
final class MapBoxView: UIView {
    private struct Look: Equatable, Sendable {
        var drawing: MapBoxDrawing
        var scale: CGFloat
        var pixels: CGFloat
    }

    let id: UUID
    private let folder: URL
    private var look: Look?
    private var drawing: Task<Void, Never>?
    private let outline = UIView()
    private var isChosen = false
    private var isHovered = false
    /// Room for the shadow.
    nonisolated static let edge: CGFloat = 8
    /// About 16 MB for one box.
    private static let maximumPixels: CGFloat = 4_000_000

    init(id: UUID, folder: URL) {
        self.id = id
        self.folder = folder
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "map.box"
        outline.isHidden = true
        outline.isUserInteractionEnabled = false
        addSubview(outline)
        NotificationCenter.default.addObserver(self, selector: #selector(drawAgain), name: FormulaRepair.done, object: nil)
    }

    @objc private func drawAgain() {
        guard let old = look else { return }
        look = nil
        show(old.drawing, scale: old.scale, atOnce: false)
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
    /// - Parameter atOnce: otherwise the picture is made elsewhere and comes a
    ///   moment later. Until then the old one is as large as the new one.
    func show(_ drawing: MapBoxDrawing, scale: CGFloat, atOnce: Bool) {
        guard scale > 0 else { return }
        let points = drawing.size.size.width * drawing.size.size.height * scale * scale
        let most = (Self.maximumPixels / max(points, 1)).squareRoot()
        let new = Look(drawing: drawing, scale: scale, pixels: min(max(traitCollection.displayScale, 1), most))
        guard new != look else { return }
        look = new
        accessibilityLabel = drawing.spoken
        self.drawing?.cancel()
        if atOnce {
            layer.contents = Self.picture(new, folder: folder)
        } else {
            self.drawing = Task { [weak self, folder] in
                let picture = await Self.pictureElsewhere(new, folder: folder)
                if !Task.isCancelled, let self, look == new { layer.contents = picture }
            }
        }
    }

    @concurrent
    private nonisolated static func pictureElsewhere(_ look: Look, folder: URL) async -> CGImage? {
        Task.isCancelled ? nil : picture(look, folder: folder)
    }

    private nonisolated static func picture(_ look: Look, folder: URL) -> CGImage? {
        let paper = look.drawing.size.size, format = UIGraphicsImageRendererFormat()
        format.scale = look.pixels
        let size = CGSize(width: (paper.width + 2 * edge) * look.scale, height: (paper.height + 2 * edge) * look.scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: look.scale, y: look.scale)
            context.translateBy(x: edge, y: edge)
            look.drawing.draw(in: context, folder: folder)
        }.cgImage
    }

    /// One part of it, to lift it.
    func picture(of place: CGRect) -> UIImage? {
        guard let look, let whole = Self.picture(look, folder: folder) else { return nil }
        let size = look.scale * look.pixels
        let area = CGRect(x: (place.minX + Self.edge) * size, y: (place.minY + Self.edge) * size, width: place.width * size, height: place.height * size)
        return whole.cropping(to: area).map { UIImage(cgImage: $0, scale: look.pixels, orientation: .up) }
    }

    func setChosen(_ isChosen: Bool, accent: UIColor) {
        self.isChosen = isChosen
        showOutline(accent)
        if isChosen { accessibilityTraits.insert(.selected) } else { accessibilityTraits.remove(.selected) }
    }

    func setHovered(_ new: Bool, accent: UIColor) {
        guard new != isHovered else { return }
        isHovered = new
        showOutline(accent)
    }

    private func showOutline(_ accent: UIColor) {
        outline.isHidden = !isChosen && !isHovered
        outline.layer.borderWidth = isChosen ? 2.5 : 2
        outline.layer.borderColor = accent.withAlphaComponent(isChosen ? 1 : 0.45).cgColor
    }
}

/// The words of a line. Touches go through to the paper, because someone also
/// writes here and crosses them out. The map knows when a tap is on them.
final class MapLineWords: UILabel {
    /// For VoiceOver.
    var onOpen: (() -> Void)?
    private var size: CGFloat = 0
    /// How wide it is with all of its words.
    private var natural: CGFloat = 0

    override init(frame: CGRect = .zero) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityIdentifier = "map.line"
        textAlignment = .center
        lineBreakMode = .byTruncatingTail
        layer.masksToBounds = true
        layer.borderWidth = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func accessibilityActivate() -> Bool {
        onOpen?()
        return onOpen != nil
    }

    /// - Parameter place: its middle counts, and it is never wider than that.
    ///   Without a width it is as wide as its words.
    func show(_ words: String, edge: UIColor, at place: CGRect, scale: CGFloat, ink: MapInk) {
        backgroundColor = ink.ground
        textColor = ink.words
        let height = max(26 * scale, 14)
        if words != text || height != size {
            (text, size) = (words, height)
            font = .systemFont(ofSize: height * 0.6, weight: .medium)
            layer.cornerRadius = height / 2
            let most = CGSize(width: 1000, height: height)
            bounds.size = CGSize(width: sizeThatFits(most).width.rounded(.up) + height * 0.7, height: height)
            natural = bounds.width
        }
        layer.borderColor = edge.cgColor
        bounds.size.width = place.width > 0 ? min(natural, max(place.width, height)) : natural
        center = CGPoint(x: place.midX, y: place.midY)
    }
}

/// A small round button on the map.
final class MapRoundButton: UIButton {
    /// How large it is to touch. Most of them lie where someone also draws, so
    /// they take little of the paper around them.
    var reach: CGFloat = 34

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min((bounds.width - reach) / 2, 0), dy: min((bounds.height - reach) / 2, 0)).contains(point)
    }

    func show(_ title: String?, symbol: String?, color: UIColor, isFilled: Bool, height: CGFloat, ink: MapInk = MapInk()) {
        var style = UIButton.Configuration.filled()
        style.cornerStyle = .capsule
        style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: height * 0.2, bottom: 0, trailing: height * 0.2)
        style.baseBackgroundColor = isFilled ? color : ink.ground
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
    /// It stays on the map without a box. Nobody may give it the keyboard then.
    var isInUse = false
    /// The pencil is close: its line belongs to the paper below.
    var letsPass = false

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { !letsPass && super.point(inside: point, with: event) }

    override var canBecomeFirstResponder: Bool { isInUse }

    override var keyCommands: [UIKeyCommand]? {
        let tab = UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(tabbed))
        tab.wantsPriorityOverSystemBehavior = true
        return [tab]
    }

    @objc private func tabbed() { onTab?() }

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.insetBy(dx: bounds.height * 0.25, dy: 0) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
}
