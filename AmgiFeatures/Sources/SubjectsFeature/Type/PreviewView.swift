//
//  PreviewView.swift
//  SubjectsFeature
//

import Handwriting
import Theme
import UIKit

/// The small preview below the writing. The page passes taps on the
/// formula to the canvas. The close button takes its own touches.
final class PreviewView: UIView {
    private let preview: WritingPreview
    private var images: [UIImageView] = []
    private var choices: [(text: String, view: UILabel)] = []
    private let caption = UILabel()
    private let close = UIButton(type: .system)
    private static let closeSize: CGFloat = 44
    /// Around signs that are not clear, and around the one that is changed.
    private let unsure = CAShapeLayer()
    private let chosen = CAShapeLayer()
    /// The signs, on this view.
    private var signs: [(sign: WritingPreview.Sign, rect: CGRect)] = []
    private var shown: WritingPreview.Shown?
    private let accept = UIButton(type: .system)

    static let padding: CGFloat = 12
    static let gap: CGFloat = 10
    static let choice: CGFloat = 46
    private static let space: CGFloat = 6
    /// A finger is larger than a small sign.
    private static let reach: CGFloat = 22

    init(_ preview: WritingPreview) {
        self.preview = preview
        super.init(frame: .zero)
        close.setImage(UIImage(systemName: "xmark"), for: .normal)
        close.accessibilityLabel = L("Dismiss Handwriting Suggestion")
        close.accessibilityIdentifier = "preview.dismiss"
        close.addAction(UIAction { [weak preview] _ in preview?.dismiss() }, for: .touchUpInside)
        addSubview(close)
        accept.setImage(UIImage(systemName: "checkmark"), for: .normal)
        accept.accessibilityLabel = L("Accept Handwriting Suggestion")
        accept.accessibilityIdentifier = "preview.accept"
        accept.addAction(UIAction { [weak preview] _ in preview?.accept() }, for: .touchUpInside)
        addSubview(accept)
        accessibilityIdentifier = "preview"
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 3)
        caption.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13), maximumPointSize: 18)
        caption.numberOfLines = 2
        addSubview(caption)
        for (line, isDashed) in [(unsure, true), (chosen, false)] {
            line.fillColor = nil
            line.lineWidth = 2
            if isDashed { line.lineDashPattern = [4, 3] }
            layer.addSublayer(line)
        }
        unsure.strokeColor = UIColor.systemOrange.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: What it shows

    /// - Parameters:
    ///   - area: of the writing, on the page.
    ///   - room: what is seen of the page.
    ///   - paper: of the page.
    func show(_ new: WritingPreview.Shown, area: CGRect, in room: CGRect, accent: UIColor, paper: PaperTint, canAccept: Bool = true) {
        let isSame = shown == new
        let ink = MapInk(on: paper), black = ink.isNight ? ink.words : .black
        // Ink is made for paper.
        backgroundColor = ink.ground
        layer.borderColor = black.withAlphaComponent(0.15).cgColor
        caption.textColor = black.withAlphaComponent(0.6)
        // The formulas are black, and see-through around them.
        tintColor = black
        accept.isHidden = !canAccept || !preview.canAccept
        if !isSame {
            shown = new
            images.forEach { $0.removeFromSuperview() }
            images = new.rows.map { row in
                let view = UIImageView(image: ink.isNight ? row.image.withRenderingMode(.alwaysTemplate) : row.image)
                view.isAccessibilityElement = true
                view.accessibilityIdentifier = "preview.formula"
                view.accessibilityLabel = row.line.signs.filter(\.isVisible).map { TeXSigns.shown($0.text) }.joined(separator: " ")
                addSubview(view)
                return view
            }
        }
        chosen.strokeColor = accent.cgColor
        showChoices(accent: accent, black: black)
        caption.text = words(new)
        caption.isHidden = caption.text == nil
        place(below: area, in: room, isSoft: isSame)
        if !isSame { UIAccessibility.post(notification: .announcement, argument: images.first?.accessibilityLabel) }
    }

    private func words(_ new: WritingPreview.Shown) -> String? {
        if preview.open != nil { return preview.choices.count > 1 ? nil : L("Scribble over it and write it again.") }
        let lines = new.rows.map(\.line)
        if lines.contains(where: { $0.signs.contains(where: \.isUnsure) }) { return L("Which sign is it? Tap the marked one.") }
        if lines.contains(where: \.missesInk) { return L("Not all of it was read. Write the missing part again.") }
        return preview.needsHint ? L("A wrong sign? Tap it.") : nil
    }

    private func showChoices(accent: UIColor, black: UIColor) {
        let new = preview.choices.count > 1 ? preview.choices : []
        if new != choices.map(\.text) {
            choices.forEach { $0.view.removeFromSuperview() }
            choices = new.map { text in
                let view = UILabel()
                view.text = TeXSigns.shown(text)
                view.font = Letters.book.font(size: 24)
                view.adjustsFontSizeToFitWidth = true
                view.minimumScaleFactor = 0.5
                view.textAlignment = .center
                view.layer.cornerRadius = 9
                view.layer.cornerCurve = .continuous
                view.clipsToBounds = true
                view.accessibilityIdentifier = "preview.choice.\(TeXSigns.shown(text))"
                view.accessibilityTraits = .button
                addSubview(view)
                return (text, view)
            }
        }
        for (number, one) in choices.enumerated() {
            one.view.textColor = number == 0 ? accent : black
            one.view.backgroundColor = black.withAlphaComponent(0.06)
            one.view.layer.borderWidth = number == 0 ? 1.5 : 0
            one.view.layer.borderColor = accent.cgColor
        }
    }

    // MARK: Its place

    func place(below area: CGRect, in room: CGRect, isSoft: Bool = false) {
        guard let shown else { return }
        let most = max(min(room.width - 2 * Self.gap, 620), 160), inner = most - 2 * Self.padding
        var y = Self.closeSize, width: CGFloat = Self.closeSize * 2
        signs = []
        for (number, row) in shown.rows.enumerated() {
            let size = row.image.size, factor = min(1, inner / max(size.width, 1))
            let frame = CGRect(x: Self.padding, y: y, width: size.width * factor, height: size.height * factor)
            images[number].frame = frame
            for (place, rect) in row.places {
                let rect = rect.applying(CGAffineTransform(scaleX: factor, y: factor)).offsetBy(dx: frame.minX, dy: frame.minY)
                signs.append((WritingPreview.Sign(row: number, place: place), rect))
            }
            y = frame.maxY + 2
            width = max(width, frame.width)
        }
        if !choices.isEmpty {
            let inRow = max(Int((inner + Self.space) / (Self.choice + Self.space)), 1)
            y += Self.space
            for (number, one) in choices.enumerated() {
                let column = CGFloat(number % inRow), line = CGFloat(number / inRow)
                one.view.frame = CGRect(
                    x: Self.padding + column * (Self.choice + Self.space), y: y + line * (Self.choice + Self.space), width: Self.choice, height: Self.choice
                )
                width = max(width, one.view.frame.maxX - Self.padding)
            }
            y = (choices.last?.view.frame.maxY ?? y) + 2
        }
        if !caption.isHidden {
            let size = caption.sizeThatFits(CGSize(width: inner, height: 60))
            caption.frame = CGRect(x: Self.padding, y: y, width: min(size.width, inner), height: size.height)
            y = caption.frame.maxY + 2
            width = max(width, caption.frame.width)
        }
        let size = CGSize(width: width + 2 * Self.padding, height: y + Self.padding - 2)
        close.frame = CGRect(x: size.width - Self.closeSize, y: 0, width: Self.closeSize, height: Self.closeSize)
        accept.frame = CGRect(x: size.width - 2 * Self.closeSize, y: 0, width: Self.closeSize, height: Self.closeSize)
        let new = CGRect(origin: Self.origin(of: size, below: area, in: room), size: size)
        if isSoft, new != frame, window != nil, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.15, delay: 0, options: .beginFromCurrentState) { self.frame = new }
        } else {
            frame = new
        }
        layer.shadowPath = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: layer.cornerRadius).cgPath
        drawMarks()
    }

    /// Below the writing. Without the room there it lies above it, so that the
    /// writing is always in sight.
    static func origin(of size: CGSize, below area: CGRect, in room: CGRect) -> CGPoint {
        let x = min(max(area.minX, room.minX + gap), max(room.maxX - gap - size.width, room.minX + gap))
        let below = area.maxY + gap, above = area.minY - gap - size.height
        if below + size.height <= room.maxY - gap { return CGPoint(x: x, y: max(below, room.minY + gap)) }
        if above >= room.minY + gap { return CGPoint(x: x, y: min(above, room.maxY - gap - size.height)) }
        return CGPoint(x: x, y: max(room.maxY - gap - size.height, room.minY + gap))
    }

    private func drawMarks() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let marked = UIBezierPath(), open = UIBezierPath()
        for (sign, rect) in signs {
            let frame = UIBezierPath(rect: rect.insetBy(dx: -3, dy: -2))
            if sign == preview.open {
                open.append(frame)
            } else if shown?.rows[sign.row].line.signs.indices.contains(sign.place) == true, shown?.rows[sign.row].line.signs[sign.place].isUnsure == true {
                marked.append(frame)
            }
        }
        unsure.path = marked.cgPath
        chosen.path = open.cgPath
    }

    // MARK: Taps

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !accept.isHidden, let hit = accept.hitTest(convert(point, to: accept), with: event) { return hit }
        return close.hitTest(convert(point, to: close), with: event)
    }

    /// - Parameter point: on the page.
    func hit(_ point: CGPoint) -> WritingPreview.Hit? {
        guard frame.insetBy(dx: -4, dy: -4).contains(point) else { return nil }
        let point = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        if let choice = choices.first(where: { $0.view.frame.insetBy(dx: -Self.space / 2, dy: -Self.space / 2).contains(point) }) { return .choice(choice.text) }
        return Self.nearest(to: point, among: signs).map { .sign($0) } ?? .nothing
    }

    /// Of two signs below the finger it is the one with the nearer middle.
    static func nearest(to point: CGPoint, among signs: [(sign: WritingPreview.Sign, rect: CGRect)]) -> WritingPreview.Sign? {
        signs.compactMap { sign, rect -> (WritingPreview.Sign, CGFloat)? in
            let away = hypot(max(rect.minX - point.x, 0, point.x - rect.maxX), max(rect.minY - point.y, 0, point.y - rect.maxY))
            return away < reach ? (sign, away + hypot(rect.midX - point.x, rect.midY - point.y) / 50) : nil
        }.min { $0.1 < $1.1 }?.0
    }
}
