//
//  InkControls.swift
//  ReviewFeature
//

import SwiftUI
import Theme

/// Toolbar button: a tap shows or hides Apple's tool palette, a long press
/// chooses where to write.
struct InkMenu: View {
    let ink: InkModel

    var body: some View {
        Menu {
            Picker(selection: Binding(get: { ink.placement }, set: { ink.setPlacement($0) })) {
                Label(L("Write on Card"), systemImage: "pencil.and.scribble").tag(InkPlacement.card)
                Label(L("Side Page"), systemImage: "rectangle.split.2x1").tag(InkPlacement.page)
                Label(L("Writing Off"), systemImage: "pencil.slash").tag(InkPlacement.off)
            } label: {
                Text("Writing", bundle: .module)
            }
            .pickerStyle(.inline)

            Section {
                Toggle(isOn: Binding(get: { ink.allowsFinger }, set: { ink.setAllowsFinger($0) })) {
                    Label(L("Draw with Finger"), systemImage: "hand.draw")
                }
                Button(role: .destructive) {
                    ink.clear()
                } label: {
                    Label(L("Clear Writing"), systemImage: "trash")
                }
                .disabled(ink.placement == .off)
            }
        } label: {
            Label(L("Writing"), systemImage: ink.showsPalette ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
        } primaryAction: {
            ink.togglePalette()
        }
        .accessibilityIdentifier("review.ink.menu")
    }
}

/// The blank page beside (or below) the card.
struct InkPagePanel: View {
    let ink: InkModel

    @Environment(\.palette) private var palette

    var body: some View {
        InkCanvas(ink: ink, surface: .page, state: ink.canvasState(for: .page))
            .background(palette.surface)
    }
}
