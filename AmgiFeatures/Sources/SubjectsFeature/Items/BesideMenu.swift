//
//  BesideMenu.swift
//  SubjectsFeature
//

import AppCore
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

    private(set) var buttons: [UIButton] = []
    /// What the last tapped button holds, such as the colours. It is a part of
    /// the bar, so it goes where the bar goes.
    private(set) var list: BesideList?
    private weak var opener: UIButton?
    private var isAboveThing = true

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
        isAboveThing = frame.midY < area.midY
        placeList()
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
        guard touch.view?.isDescendant(of: self) != true else { return }
        close()
    }

    override func accessibilityPerformEscape() -> Bool {
        if list == nil { close() } else { closeList() }
        return true
    }

    // MARK: The list of a button

    /// The list hangs outside of the bar, and it still belongs to it.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || list?.frame.contains(point) == true
    }

    /// Apple's own menus never open from a bar that lies right in the window,
    /// so the bar has a list of its own.
    private func open(_ menu: UIMenu, from button: UIButton) {
        let isSame = opener === button && list != nil
        closeList()
        guard !isSame else { return }
        let new = BesideList(menu, tint: tintColor) { [weak self] in self?.choose($0) } onOpen: { [weak self, weak button] inner in
            guard let self, let button else { return }
            closeList()
            open(inner, from: button)
        }
        addSubview(new)
        list = new
        opener = button
        button.isSelected = true
        placeList()
        UIAccessibility.post(notification: .layoutChanged, argument: new.rows.first)
    }

    private func closeList() {
        list?.removeFromSuperview()
        list = nil
        opener?.isSelected = false
        opener = nil
    }

    private func placeList() {
        guard let list, let opener, let screen = superview.map({ $0.bounds.inset(by: $0.safeAreaInsets) }) else { return }
        let button = opener.convert(opener.bounds, to: superview)
        let place = Self.listFrame(of: list.wholeSize, at: button.midX, bar: frame, isUpFirst: isAboveThing, screen: screen)
        list.frame = place.offsetBy(dx: -frame.minX, dy: -frame.minY)
    }

    /// Away from the chosen thing, so that it stays in sight. Without the room
    /// there it opens to the other side, and a long one can be pushed.
    static func listFrame(of size: CGSize, at x: CGFloat, bar: CGRect, isUpFirst: Bool, screen: CGRect) -> CGRect {
        let up = bar.minY - 2 * edge - screen.minY, down = screen.maxY - bar.maxY - 2 * edge
        let isUp = isUpFirst ? up >= size.height || up >= down : down < size.height && up > down
        let height = min(size.height, max(isUp ? up : down, 0)), width = min(size.width, screen.width - 2 * edge)
        let left = min(max(x - width / 2, screen.minX + edge), screen.maxX - width - edge)
        return CGRect(x: left, y: isUp ? bar.minY - edge - height : bar.maxY + edge, width: width, height: height)
    }

    // MARK: Buttons

    private func button(_ element: UIMenuElement) -> UIButton {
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
        let button = UIButton(configuration: look)
        button.accessibilityIdentifier = "beside.\(element.title)"
        button.isPointerInteractionEnabled = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 56).isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 58).isActive = true
        if let menu = element as? UIMenu {
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }
                open(menu, from: button)
            }, for: .touchUpInside)
        } else if let action {
            button.isEnabled = !action.attributes.contains(.disabled)
            button.addAction(UIAction { [weak self] _ in self?.choose(action) }, for: .touchUpInside)
        }
        return button
    }

    private func choose(_ action: UIAction) {
        LastSteps.note("chose “\(action.title)”")
        // Such as larger letters: someone taps it until it looks right.
        guard !action.attributes.contains(.keepsMenuPresented) else { return action.performWithSender(nil, target: nil) }
        close()
        action.performWithSender(nil, target: nil)
    }
}

/// What a button of the bar holds, one below the other.
final class BesideList: UIView {
    private(set) var rows: [UIButton] = []
    private let scroll = UIScrollView()
    private let column = UIStackView()

    private static let corner: CGFloat = 20
    private static let edge: CGFloat = 6

    init(_ menu: UIMenu, tint: UIColor, onChoose: @escaping (UIAction) -> Void, onOpen: @escaping (UIMenu) -> Void) {
        super.init(frame: .zero)
        tintColor = tint
        accessibilityIdentifier = "beside.list"
        maximumContentSizeCategory = .accessibilityLarge
        backgroundColor = .secondarySystemGroupedBackground
        layer.cornerRadius = Self.corner
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.5
        layer.borderColor = UIColor.separator.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 4)
        column.axis = .vertical
        for (number, group) in Self.groups(of: menu).enumerated() {
            if number > 0 { column.addArrangedSubview(Self.line()) }
            if !group.title.isEmpty { column.addArrangedSubview(Self.heading(group.title)) }
            let own = group.elements.map { row($0, isTile: group.isRow, onChoose: onChoose, onOpen: onOpen) }
            rows += own
            if group.isRow {
                let line = UIStackView(arrangedSubviews: own)
                line.distribution = .fillEqually
                line.spacing = 2
                column.addArrangedSubview(line)
            } else {
                for row in own { column.addArrangedSubview(row) }
            }
        }
        scroll.addSubview(column)
        scroll.layer.cornerRadius = Self.corner
        scroll.layer.cornerCurve = .continuous
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var wholeSize: CGSize {
        let size = column.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return CGSize(width: max(size.width, 200) + 2 * Self.edge, height: size.height + 2 * Self.edge)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let whole = wholeSize
        scroll.frame = bounds
        column.frame = CGRect(x: Self.edge, y: Self.edge, width: bounds.width - 2 * Self.edge, height: whole.height - 2 * Self.edge)
        scroll.contentSize = CGSize(width: bounds.width, height: whole.height)
        scroll.isScrollEnabled = whole.height > bounds.height + 1
        scroll.delaysContentTouches = scroll.isScrollEnabled
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Self.corner).cgPath
    }

    struct Group {
        var title = ""
        /// Beside each other, as Apple's menu shows them too.
        var isRow = false
        var elements: [UIMenuElement] = []
    }

    /// Lists that Apple's menu would show in place are groups with a line
    /// between them.
    static func groups(of menu: UIMenu) -> [Group] {
        var groups = [Group()]
        for element in menu.children {
            if let inner = element as? UIMenu, inner.options.contains(.displayInline) {
                var own = Self.groups(of: inner)
                if !own.isEmpty {
                    if own[0].title.isEmpty { own[0].title = inner.title }
                    if inner.preferredElementSize == .medium { own[0].isRow = true }
                }
                groups += own
                groups.append(Group())
            } else {
                groups[groups.count - 1].elements.append(element)
            }
        }
        return groups.filter { !$0.elements.isEmpty }
    }

    private static func heading(_ title: String) -> UIView {
        var look = UIButton.Configuration.plain()
        look.attributedTitle = AttributedString(title, attributes: .init([.font: UIFont.preferredFont(forTextStyle: .caption1)]))
        look.baseForegroundColor = .secondaryLabel
        look.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 2, trailing: 16)
        let heading = UIButton(configuration: look)
        heading.contentHorizontalAlignment = .leading
        heading.isUserInteractionEnabled = false
        heading.accessibilityTraits = .header
        return heading
    }

    private static func line() -> UIView {
        let line = UIView()
        line.backgroundColor = .separator
        line.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
        return line
    }

    private func row(
        _ element: UIMenuElement, isTile: Bool, onChoose: @escaping (UIAction) -> Void, onOpen: @escaping (UIMenu) -> Void
    ) -> UIButton {
        let action = element as? UIAction
        let isRed = action?.attributes.contains(.destructive) == true, isOn = action?.state == .on
        var look = UIButton.Configuration.plain()
        look.title = element.title
        look.image = element.image.map { picture($0, isRed: isRed) }
        look.imagePadding = 10
        look.titleLineBreakMode = .byTruncatingTail
        look.baseForegroundColor = isRed ? .systemRed : .label
        look.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 16)
        look.background.cornerRadius = 14
        if isOn { look.background.backgroundColor = tintColor.withAlphaComponent(0.14) }
        if isTile {
            look.attributedTitle = AttributedString(element.title, attributes: .init([.font: UIFont.preferredFont(forTextStyle: .caption1)]))
            look.imagePlacement = .top
            look.imagePadding = 4
            look.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6)
        }
        let row = UIButton(configuration: look)
        row.contentHorizontalAlignment = isTile ? .center : .leading
        row.isPointerInteractionEnabled = true
        row.accessibilityIdentifier = "beside.\(element.title)"
        if isOn { row.accessibilityTraits.insert(.selected) }
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        if let inner = element as? UIMenu {
            row.addAction(UIAction { _ in onOpen(inner) }, for: .touchUpInside)
        } else if let action {
            row.isEnabled = !action.attributes.contains(.disabled)
            row.addAction(UIAction { _ in onChoose(action) }, for: .touchUpInside)
        }
        return row
    }

    /// All in a field of the same width, so that the words begin below each
    /// other.
    private func picture(_ image: UIImage, isRed: Bool) -> UIImage {
        var image = image
        if image.isSymbolImage, image.renderingMode != .alwaysOriginal {
            image = image.withConfiguration(UIImage.SymbolConfiguration(textStyle: .body))
                .withTintColor(isRed ? .systemRed : tintColor, renderingMode: .alwaysOriginal)
        }
        let field = CGSize(width: max(28, image.size.width), height: max(24, image.size.height))
        return UIGraphicsImageRenderer(size: field).image { _ in
            image.draw(at: CGPoint(x: (field.width - image.size.width) / 2, y: (field.height - image.size.height) / 2))
        }.withRenderingMode(.alwaysOriginal)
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
