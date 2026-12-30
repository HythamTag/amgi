//
//  SizeFrame.swift
//  SubjectsFeature
//

import UIKit

/// The line around a chosen thing, with the eight points that change its size.
/// It takes no touches: the pencil writes through it, and the fingers belong to
/// `PageHands`.
final class SizeFrame: UIView {
    static let point: CGFloat = 14

    private let points = SizePoint.allCases.map { (place: $0, view: UIView()) }

    init(line: CGFloat = 2, corner: CGFloat = 4) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.borderWidth = line
        layer.cornerRadius = corner
        for point in points {
            point.view.isUserInteractionEnabled = false
            point.view.backgroundColor = .white
            point.view.layer.borderWidth = 2
            point.view.bounds = CGRect(x: 0, y: 0, width: Self.point, height: Self.point)
            point.view.layer.cornerRadius = Self.point / 2
            addSubview(point.view)
        }
        tintColorDidChange()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Of the points.
    func fill(_ colour: UIColor) { for point in points { point.view.backgroundColor = colour } }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        layer.borderColor = tintColor.cgColor
        for point in points { point.view.layer.borderColor = tintColor.cgColor }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for point in points { point.view.center = point.place.point(of: bounds) }
    }
}
