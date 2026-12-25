//
//  LargeFrameView.swift
//  SubjectsFeature
//

import Theme
import UIKit

/// Shows on the page what is in the panel for large writing. Its handle moves
/// it; everywhere else the pen writes through it.
final class LargeFrameView: UIView {
    private static let side: CGFloat = 32
    private let handle = UIImageView(image: UIImage(
        systemName: "arrow.up.and.down.and.arrow.left.and.right",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
    ))
    private var start = CGPoint.zero
    /// The new upper left corner, in the coordinates of the view above.
    var onMove: ((CGPoint) -> Void)?
    private(set) var isMoving = false

    init() {
        super.init(frame: .zero)
        layer.borderWidth = 2
        layer.cornerRadius = 6
        handle.contentMode = .center
        handle.tintColor = .white
        handle.layer.cornerRadius = Self.side / 2
        addSubview(handle)
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(moved)))
        isAccessibilityElement = true
        accessibilityLabel = L("What you write on in large")
        accessibilityIdentifier = "large.frame"
        accessibilityHint = L("Drag the handle to another place")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        layer.borderColor = tintColor.cgColor
        handle.backgroundColor = tintColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        handle.frame = CGRect(x: bounds.maxX - Self.side / 2, y: bounds.maxY - Self.side / 2, width: Self.side, height: Self.side)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { handle.frame.insetBy(dx: -8, dy: -8).contains(point) }

    @objc private func moved(_ pan: UIPanGestureRecognizer) {
        if pan.state == .began { start = frame.origin }
        isMoving = pan.state == .began || pan.state == .changed
        let move = pan.translation(in: superview)
        onMove?(CGPoint(x: start.x + move.x, y: start.y + move.y))
    }
}
