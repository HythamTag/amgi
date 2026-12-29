//
//  BesideMenu.swift
//  SubjectsFeature
//

import Theme
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The buttons for something that was chosen, right beside it. Apple's menu
/// shows three of them and hides the others behind an arrow; here all are in
/// sight, with a picture over each word.
@MainActor
final class BesideMenu {
    private weak var owner: UIView?
    private let area: () -> CGRect?
    private let elements: () -> [UIMenuElement]
    private weak var bar: BesideBar?

    /// - Parameters:
    ///   - owner: what the thing lies on.
    ///   - area: of the thing, in its owner. `nil` while it is out of sight.
    init(for owner: UIView, area: @escaping () -> CGRect?, elements: @escaping () -> [UIMenuElement]) {
        self.owner = owner
        self.area = area
        self.elements = elements
    }

    func show() {
        bar?.close(isSoft: false)
        guard let owner, let window = owner.window, let area = area() else { return }
        let elements = elements()
        guard !elements.isEmpty else { return }
        let new = BesideBar(elements, tint: owner.tintColor)
        window.addSubview(new)
        new.place(beside: owner.convert(area, to: window), in: room(of: owner, window))
        new.appear()
        bar = new
    }

    func hide() { bar?.close() }

    /// The paper has another size on the screen, or the thing went elsewhere.
    func follow() {
        guard let bar, let owner, let window = owner.window else { return }
        guard let area = area() else { return bar.close() }
        bar.place(beside: owner.convert(area, to: window), in: room(of: owner, window))
    }

    /// What is seen of the paper.
    private func room(of owner: UIView, _ window: UIWindow) -> CGRect {
        let screen = window.bounds.inset(by: window.safeAreaInsets)
        var above = owner.superview
        while let view = above, !(view is UIScrollView) { above = view.superview }
        guard let scroll = above as? UIScrollView else { return screen }
        let seen = scroll.convert(scroll.bounds.inset(by: scroll.adjustedContentInset), to: window).intersection(screen)
        return seen.isNull ? screen : seen
    }
}

/// It goes away with the next touch somewhere else, and that touch still does
/// what it always does.
final class BesideBar: UIView {
    private let scroll = UIScrollView()
    private let row = UIStackView()
    private let watcher = TouchWatcher()
    private var isClosed = false

    /// Between the thing and the bar. The points at its corners stay free.
    static let gap: CGFloat = 14
    private static let edge: CGFloat = 8
    private static let corner: CGFloat = 20

    private(set) var buttons: [BesideButton] = []

    init(_ elements: [UIMenuElement], tint: UIColor) {
        super.init(frame: .zero)
        tintColor = tint
        accessibilityIdentifier = "beside"
        maximumContentSizeCategory = .accessibilityLarge
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = Self.corner
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 4)
        buttons = elements.map { button($0) }
        for button in buttons { row.addArrangedSubview(button) }
        scroll.addSubview(row)
        scroll.showsHorizontalScrollIndicator = false
        scroll.layer.cornerRadius = Self.corner
        scroll.layer.cornerCurve = .continuous
        addSubview(scroll)
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesEnded = false
        watcher.onTouch = { [weak self] in self?.touched($0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Its place

    func place(beside area: CGRect, in room: CGRect) {
        guard let screen = superview.map({ $0.bounds.inset(by: $0.safeAreaInsets) }) else { return }
        let whole = row.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize), side = Self.edge
        let size = CGSize(width: min(whole.width + 2 * side, screen.width - 2 * side), height: whole.height)
        frame = CGRect(origin: Self.origin(of: size, beside: area, in: room, screen: screen), size: size)
        scroll.frame = bounds
        row.frame = CGRect(x: side, y: 0, width: whole.width, height: whole.height)
        scroll.contentSize = CGSize(width: whole.width + 2 * side, height: whole.height)
        // On a phone the row can be pushed; where all of it fits, a button
        // answers at once.
        scroll.isScrollEnabled = scroll.contentSize.width > size.width
        scroll.delaysContentTouches = scroll.isScrollEnabled
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.corner).cgPath
    }

    /// Above the thing, or else below it. Over a thing that fills the paper it
    /// lies at the top.
    /// - Parameter room: what is seen of the paper.
    static func origin(of size: CGSize, beside area: CGRect, in room: CGRect, screen: CGRect) -> CGPoint {
        let seen = area.intersection(room), near = seen.isNull ? area : seen
        let x = min(max(near.midX - size.width / 2, screen.minX + edge), max(screen.maxX - size.width - edge, screen.minX + edge))
        let above = near.minY - gap - size.height, below = near.maxY + gap
        if above >= room.minY { return CGPoint(x: x, y: min(above, room.maxY - size.height)) }
        if below + size.height <= room.maxY { return CGPoint(x: x, y: max(below, room.minY)) }
        return CGPoint(x: x, y: room.minY + edge)
    }

    // MARK: Coming and going

    func appear() {
        window?.addGestureRecognizer(watcher)
        // On dark paper nobody sees a shadow.
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        alpha = 0
        UIView.animate(withDuration: 0.12) { self.alpha = 1 }
        UIAccessibility.post(notification: .layoutChanged, argument: buttons.first)
    }

    func close(isSoft: Bool = true) {
        guard !isClosed else { return }
        isClosed = true
        isUserInteractionEnabled = false
        watcher.view?.removeGestureRecognizer(watcher)
        guard isSoft, window != nil else { return removeFromSuperview() }
        UIView.animate(withDuration: 0.12) { self.alpha = 0 } completion: { _ in self.removeFromSuperview() }
    }

    private func touched(_ touch: UITouch) {
        // The touch that closes the list of a button leaves the bar there.
        guard !buttons.contains(where: \.isOpen), touch.view?.isDescendant(of: self) != true else { return }
        close()
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }

    // MARK: Buttons

    private func button(_ element: UIMenuElement) -> BesideButton {
        let action = element as? UIAction, colour: UIColor = action?.attributes.contains(.destructive) == true ? .systemRed : .label
        var look = UIButton.Configuration.plain()
        look.image = colour == .label ? element.image?.withTintColor(tintColor, renderingMode: .alwaysOriginal) : element.image
        look.imagePlacement = .top
        look.imagePadding = 5
        look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body)
        look.attributedTitle = AttributedString(element.title, attributes: .init([.font: UIFont.preferredFont(forTextStyle: .caption1)]))
        look.titleLineBreakMode = .byTruncatingTail
        look.baseForegroundColor = colour
        look.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 9, bottom: 9, trailing: 9)
        let button = BesideButton(configuration: look)
        button.accessibilityIdentifier = "beside.\(element.title)"
        button.isPointerInteractionEnabled = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 58).isActive = true
        if let menu = element as? UIMenu {
            button.menu = closing(menu)
            button.showsMenuAsPrimaryAction = true
            // In the same order when it opens upwards.
            button.preferredMenuElementOrder = .fixed
        } else if let action {
            button.isEnabled = !action.attributes.contains(.disabled)
            button.addAction(UIAction { [weak self] _ in self?.choose(action) }, for: .touchUpInside)
        }
        return button
    }

    private func choose(_ action: UIAction) {
        close()
        action.performWithSender(nil, target: nil)
    }

    /// The same list, but the bar goes away with a choice.
    private func closing(_ menu: UIMenu) -> UIMenu {
        menu.replacingChildren(menu.children.map { child in
            if let inner = child as? UIMenu { return closing(inner) }
            guard let action = child as? UIAction else { return child }
            return UIAction(
                title: action.title, subtitle: action.subtitle, image: action.image, attributes: action.attributes, state: action.state
            ) { [weak self] _ in
                // Without the bar the choice still counts.
                self?.close()
                action.performWithSender(nil, target: nil)
            }
        })
    }
}

/// It knows whether its list is open.
final class BesideButton: UIButton {
    private(set) var isOpen = false

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        isOpen = true
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        isOpen = false
    }
}

/// Sees every touch and takes none.
private final class TouchWatcher: UIGestureRecognizer {
    var onTouch: ((UITouch) -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches { onTouch?(touch) }
        state = .failed
    }
}
