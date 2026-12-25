//
//  WordLinkView.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UIKit

/// The line under a word on a slide. The page takes the taps, so that a pencil
/// can write over it.
final class WordLinkView: UIView {
    let link: WordLink

    private let onOpen: () -> Void
    private let line = CAShapeLayer()
    private let ground = CAShapeLayer()

    init(_ link: WordLink, onOpen: @escaping () -> Void) {
        self.link = link
        self.onOpen = onOpen
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(ground)
        layer.addSublayer(line)
        isAccessibilityElement = true
        accessibilityTraits = .link
        accessibilityLabel = link.box.title
        accessibilityHint = L("Shows what is on your map")
        accessibilityIdentifier = "word.link"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func accessibilityActivate() -> Bool {
        onOpen()
        return true
    }

    func place(_ frame: CGRect, scale: CGFloat, isDark: Bool) {
        self.frame = frame
        let lines = CGMutablePath(), words = CGMutablePath()
        for rect in link.rects {
            let part = CGRect(
                x: rect.minX * scale - frame.minX, y: rect.minY * scale - frame.minY, width: rect.width * scale, height: rect.height * scale
            )
            words.addRect(part)
            lines.addRect(CGRect(x: part.minX, y: part.maxY - 1, width: part.width, height: 2))
        }
        let colour = UIColor(link.tint.color(in: isDark ? .dark : .light))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ground.path = words
        ground.fillColor = colour.withAlphaComponent(0.1).cgColor
        line.path = lines
        line.fillColor = colour.cgColor
        CATransaction.commit()
    }
}
