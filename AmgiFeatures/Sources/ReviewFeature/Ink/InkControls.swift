//
//  InkControls.swift
//  ReviewFeature
//

import Handwriting
import SwiftUI
import Theme

/// Toolbar button: a tap shows or hides the pens, a long press chooses where
/// to write.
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
        } label: {
            Label(L("Writing"), systemImage: ink.showsPens ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
        } primaryAction: {
            ink.togglePens()
        }
        .accessibilityIdentifier("review.ink.menu")
    }
}

/// The same pens as on slides and paper.
struct InkBar: View {
    let ink: InkModel

    var body: some View {
        PenBar(tools: ink.tools, onHide: ink.togglePens) {
            Button(L("Clear Writing"), systemImage: "trash", role: .destructive) { ink.clear() }
        }
        .padding(.bottom, AmgiSpacing.sm)
    }
}

/// The blank page beside (or below) the card.
struct InkPagePanel: View {
    let ink: InkModel

    @Environment(\.palette) private var palette

    var body: some View {
        InkCanvas(ink: ink, state: ink.canvasState(for: .page))
            .background(palette.surface)
    }
}
