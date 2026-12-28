//
//  ItemFrameView.swift
//  SubjectsFeature
//

import UIKit

/// The frame around the chosen item, with a point at each corner, and its menu.
/// It takes no touches: the pencil writes through it, and the fingers belong to
/// `PageHands`.
final class ItemFrameView: UIView, UIEditMenuInteractionDelegate {
    var menu: (() -> [UIMenuElement])?

    private(set) var item: PageItem
    private let border = UIView()
    private let handles = PageItem.Corner.allCases.map { (corner: $0, view: UIView()) }
    private lazy var menuInteraction = UIEditMenuInteraction(delegate: self)

    static let handle: CGFloat = 14
    private static let reach: CGFloat = 22

    init(item: PageItem) {
        self.item = item
        super.init(frame: .zero)
        border.isUserInteractionEnabled = false
        border.layer.borderWidth = 2
        border.layer.cornerRadius = 4
        addSubview(border)
        for handle in handles {
            handle.view.isUserInteractionEnabled = false
            handle.view.backgroundColor = .white
            handle.view.layer.borderWidth = 2
            handle.view.layer.cornerRadius = Self.handle / 2
            addSubview(handle.view)
        }
        addInteraction(menuInteraction)
        accessibilityIdentifier = "subjects.item.frame"
        tintColorDidChange()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        border.layer.borderColor = tintColor.cgColor
        for handle in handles { handle.view.layer.borderColor = tintColor.cgColor }
    }

    func show(_ item: PageItem, scale: CGFloat) {
        self.item = item
        frame = CGRect(
            x: item.rect.minX * scale, y: item.rect.minY * scale, width: item.rect.width * scale, height: item.rect.height * scale
        ).insetBy(dx: -Self.reach, dy: -Self.reach)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        border.frame = bounds.insetBy(dx: Self.reach, dy: Self.reach)
        for handle in handles {
            let center = center(of: handle.corner)
            handle.view.frame = CGRect(
                x: center.x - Self.handle / 2, y: center.y - Self.handle / 2, width: Self.handle, height: Self.handle
            )
        }
    }

    private func center(of corner: PageItem.Corner) -> CGPoint {
        let inner = bounds.insetBy(dx: Self.reach, dy: Self.reach)
        return CGPoint(x: corner.isLeft ? inner.minX : inner.maxX, y: corner.isTop ? inner.minY : inner.maxY)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }

    // MARK: Menu

    func showMenu() {
        let top = CGPoint(x: bounds.midX, y: Self.reach)
        menuInteraction.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: top))
    }

    func hideMenu() { menuInteraction.dismissMenu() }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        UIMenu(children: menu?() ?? [])
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        bounds.insetBy(dx: Self.reach, dy: Self.reach)
    }
}
