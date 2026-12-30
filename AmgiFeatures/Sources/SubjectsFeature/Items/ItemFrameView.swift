//
//  ItemFrameView.swift
//  SubjectsFeature
//

import UIKit

/// The frame around the chosen item, or around several things, with the points
/// that change its size, and its menu.
/// It takes no touches: the pencil writes through it, and the fingers belong to
/// `PageHands`.
final class ItemFrameView: UIView {
    var menu: (() -> [UIMenuElement])?

    /// `nil` around several things.
    private(set) var item: PageItem?
    private var rect = CGRect.zero
    private let border = SizeFrame()
    private lazy var beside = BesideMenu(for: self) { [weak self] in
        self.map { $0.bounds.insetBy(dx: Self.reach, dy: Self.reach) }
    } elements: { [weak self] in
        self?.menu?() ?? []
    }

    private static let reach: CGFloat = 22

    init(item: PageItem? = nil) {
        self.item = item
        super.init(frame: .zero)
        addSubview(border)
        accessibilityIdentifier = item == nil ? "subjects.picked.frame" : "subjects.item.frame"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ item: PageItem, scale: CGFloat) {
        self.item = item
        show(item.rect, scale: scale)
    }

    func show(_ rect: CGRect, scale: CGFloat) {
        self.rect = rect
        let shown = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        frame = SizePoint.frame(around: shown).insetBy(dx: -Self.reach, dy: -Self.reach)
        beside.follow()
    }

    /// The page has another size on the screen.
    func place(scale: CGFloat) { show(rect, scale: scale) }

    override func layoutSubviews() {
        super.layoutSubviews()
        border.frame = bounds.insetBy(dx: Self.reach, dy: Self.reach)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    // MARK: Menu

    func showMenu() { beside.show() }

    func hideMenu() { beside.hide() }

    override func willMove(toWindow new: UIWindow?) {
        super.willMove(toWindow: new)
        if new == nil { hideMenu() }
    }
}
