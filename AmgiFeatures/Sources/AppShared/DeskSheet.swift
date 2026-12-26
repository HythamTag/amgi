//
//  DeskSheet.swift
//  AppShared
//

package import SwiftUI
import Theme
import UI

package extension View {
    /// A sheet of paper on the desk: a card, its slide, a page to write on.
    /// They all look alike, wherever they lie beside each other.
    ///
    /// - Parameter isShown: without it the view stays the same one, so that a
    ///   web view in it is not built again.
    func deskSheet(_ paper: Color, isShown: Bool = true) -> some View {
        modifier(DeskSheet(paper: paper, isShown: isShown))
    }
}

private struct DeskSheet: ViewModifier {
    let paper: Color
    let isShown: Bool

    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: isShown ? AmgiRadius.card : 0, style: .continuous)
        content
            .clipShape(shape)
            .background {
                shape.fill(isShown ? paper : .clear)
                    .amgiChromeShadow(shape, radius: 10, y: 5, opacity: 0.12, isEnabled: isShown)
            }
            // At night a shadow is not enough.
            .overlay { shape.strokeBorder(isShown ? palette.border : .clear, lineWidth: 1).allowsHitTesting(false) }
    }
}
