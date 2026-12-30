//
//  PKDrawing+Picture.swift
//  SubjectsFeature
//

import PencilKit
import UIKit

extension PKDrawing {
    /// A picture of the ink, or `nil` for empty paper.
    func picture(scale: CGFloat = 2, isDark: Bool = false) -> UIImage? {
        guard !strokes.isEmpty, !bounds.isEmpty else { return nil }
        return picture(of: bounds.insetBy(dx: -12, dy: -12), scale: scale, isDark: isDark)
    }

    /// In the colours for its paper, whatever the theme of the app.
    func picture(of rect: CGRect, scale: CGFloat, isDark: Bool = false) -> UIImage {
        var picture = UIImage()
        UITraitCollection(userInterfaceStyle: isDark ? .dark : .light).performAsCurrent {
            picture = image(from: rect, scale: scale)
        }
        return picture
    }
}
