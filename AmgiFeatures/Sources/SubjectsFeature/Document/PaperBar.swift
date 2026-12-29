//
//  PaperBar.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

extension View {
    /// The ground of everything that lies over paper. Paper is white in the
    /// dark look too, and white words on glass over it can't be read, so this
    /// one lets nothing through.
    func paperBar(in shape: some InsettableShape) -> some View { modifier(PaperBarModifier(shape: shape)) }
}

private struct PaperBarModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.palette) private var palette
    let shape: S

    func body(content: Content) -> some View {
        content.background { shape.fill(palette.surfaceElevated).amgiChromeShadow(shape, radius: 14, y: 4, opacity: 0.16) }
    }
}
