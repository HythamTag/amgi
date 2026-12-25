//
//  ItemFrameView.swift
//  SubjectsFeature
//

import UIKit

/// The frame around the chosen item. It moves the item, its corners change the
/// size, and a tap opens the menu.
final class ItemFrameView: UIView, UIGestureRecognizerDelegate, UIEditMenuInteractionDelegate {
    /// `isEnd` once the finger is up.
    var onChange: ((_ new: PageItem, _ isEnd: Bool) -> Void)?
    var onEdit: (() -> Void)?
    var menu: (() -> [UIMenuElement])?

    private(set) var item: PageItem
    private var page = CGSize.zero
    private var scale: CGFloat = 1
    private var start: PageItem?
    private var corner: PageItem.Corner?
    private let border = UIView()
    private let handles = PageItem.Corner.allCases.map { (corner: $0, view: UIView()) }
    private lazy var menuInteraction = UIEditMenuInteraction(delegate: self)

    /// A corner is small to look at and 44 points to touch.
    private static let handle: CGFloat = 14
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
        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged))
        drag.maximumNumberOfTouches = 1
        drag.delegate = self
        addGestureRecognizer(drag)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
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

    func show(_ item: PageItem, page: CGSize, scale: CGFloat) {
        self.item = item
        self.page = page
        self.scale = scale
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

    /// Only the item and its corners. What is beside them stays free to touch.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: Self.reach, dy: Self.reach).contains(point) || corner(at: point) != nil
    }

    private func corner(at point: CGPoint) -> PageItem.Corner? {
        var nearest: PageItem.Corner?, least = Self.reach
        for corner in PageItem.Corner.allCases {
            let center = center(of: corner)
            let distance = hypot(center.x - point.x, center.y - point.y)
            guard distance <= least else { continue }
            nearest = corner
            least = distance
        }
        return nearest
    }

    // MARK: Dragging

    @objc private func dragged(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            menuInteraction.dismissMenu()
            start = item
            // Where the finger came down, not where the drag was noticed.
            let moved = gesture.translation(in: self), now = gesture.location(in: self)
            corner = corner(at: CGPoint(x: now.x - moved.x, y: now.y - moved.y))
            drag(gesture, isEnd: false)
        case .changed: drag(gesture, isEnd: false)
        case .ended:
            drag(gesture, isEnd: true)
            start = nil
        case .cancelled, .failed:
            if let start { onChange?(start, true) }
            start = nil
        default: break
        }
    }

    private func drag(_ gesture: UIPanGestureRecognizer, isEnd: Bool) {
        guard let start, scale > 0 else { return }
        // The frame itself moves, so the finger counts in the page.
        let moved = gesture.translation(in: superview)
        let move = CGSize(width: moved.x / scale, height: moved.y / scale)
        var new = (corner.map { start.resized($0, by: move, on: page) } ?? start.moved(by: move, on: page)).fitted()
        // Words can need another height than the finger wants: the lower edge
        // stays where it is.
        if corner?.isTop == true, new.text != nil { new.rect.origin.y = max(start.rect.maxY - new.rect.height, 0) }
        onChange?(new, isEnd)
    }

    /// Scrolling waits for it.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UIPanGestureRecognizer
    }

    // MARK: Menu

    @objc private func tapped() {
        if item.text != nil { onEdit?() } else { showMenu() }
    }

    func showMenu() {
        let top = CGPoint(x: bounds.midX, y: Self.reach)
        menuInteraction.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: top))
    }

    func editMenuInteraction(
        _ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        UIMenu(children: menu?() ?? [])
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, targetRectFor configuration: UIEditMenuConfiguration) -> CGRect {
        bounds.insetBy(dx: Self.reach, dy: Self.reach)
    }
}
