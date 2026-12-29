//
//  LettersMenu.swift
//  SubjectsFeature
//

import Handwriting
import Theme
import UIKit

/// Everything about how typed words look: their side, their font, shown as it
/// looks, and their size.
@MainActor
enum LettersMenu {
    static func elements(for text: TypedText, onChange: @escaping (TypedText) -> Void) -> [UIMenuElement] {
        func change(_ change: (inout TypedText) -> Void) {
            var new = text
            change(&new)
            onChange(new)
        }
        let names = [L("Small"), L("Normal"), L("Large"), L("Very Large")]
        let sizes = zip(TypedText.sizes, names).map { one, name in
            UIAction(title: name, state: text.size == one ? .on : .off) { _ in change { $0.size = one } }
        }
        return [TextSide.menu(text.side) { side in change { $0.side = side } }]
            + fonts(text.font) { font in change { $0.font = font } }
            + [UIMenu(title: L("Size"), options: .displayInline, children: sizes)]
    }

    /// - Parameter now: `nil` when it is not one of them.
    static func fonts(_ now: Letters?, onChoose: @escaping (Letters) -> Void) -> [UIMenuElement] {
        func letters(_ all: [Letters]) -> [UIAction] {
            all.map { one in UIAction(title: one.label, image: sample(one), state: now == one ? .on : .off) { _ in onChoose(one) } }
        }
        return [
            UIMenu(title: L("Like Handwriting"), options: .displayInline, children: letters(Letters.handwritten)),
            UIMenu(title: L("Clear"), options: .displayInline, children: letters(Letters.clear)),
        ]
    }

    private static func sample(_ letters: Letters) -> UIImage {
        let words = NSAttributedString(string: "Aa", attributes: [.font: letters.font(size: 20), .foregroundColor: UIColor.label])
        let size = words.size()
        return UIGraphicsImageRenderer(size: CGSize(width: max(size.width, 1), height: max(size.height, 1))).image { _ in words.draw(at: .zero) }
            .withRenderingMode(.alwaysTemplate)
    }
}
