//
//  InkControls.swift
//  ReviewFeature
//

import SwiftUI
import Theme
import UI
import UIKit

/// Toolbar button: a tap switches writing on and off, a long press chooses the
/// place and finger drawing.
struct InkMenu: View {
    let ink: InkModel

    var body: some View {
        Menu {
            Picker(selection: Binding(get: { ink.placement }, set: { ink.setPlacement($0) })) {
                Label(L("Side Page"), systemImage: "rectangle.split.2x1").tag(InkPlacement.page)
                Label(L("On the Card"), systemImage: "rectangle.and.pencil.and.ellipsis").tag(InkPlacement.card)
                Label(L("Off"), systemImage: "pencil.slash").tag(InkPlacement.off)
            } label: {
                Text("Writing", bundle: .module)
            }
            .pickerStyle(.inline)

            Toggle(isOn: Binding(get: { ink.allowsFinger }, set: { ink.setAllowsFinger($0) })) {
                Text("Draw with Finger", bundle: .module)
            }
        } label: {
            Image(systemName: ink.placement == .off ? "pencil.tip.crop.circle" : "pencil.tip.crop.circle.fill")
        } primaryAction: {
            ink.toggle()
        }
        .accessibilityLabel(L("Writing"))
        .accessibilityIdentifier("review.ink.menu")
    }
}

/// Pens, eraser and history for one surface.
struct InkToolbar: View {
    let ink: InkModel
    let surface: InkSurface

    @Environment(\.palette) private var palette

    var body: some View {
        let sheet = ink.sheet(on: surface)
        HStack(spacing: AmgiSpacing.lg) {
            ForEach(InkColor.allCases) { color in
                Button {
                    ink.select(.pen(color))
                } label: {
                    InkSwatch(color: color, isSelected: ink.tool == .pen(color))
                }
                .accessibilityLabel(color.label)
                .accessibilityAddTraits(ink.tool == .pen(color) ? .isSelected : [])
            }

            Button {
                ink.toggleEraser()
            } label: {
                Image(systemName: ink.tool == .eraser ? "eraser.fill" : "eraser")
                    .foregroundStyle(ink.tool == .eraser ? palette.accent : palette.textSecondary)
            }
            .accessibilityLabel(L("Eraser"))

            Button {
                ink.undo(on: surface)
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!sheet.canUndo)
            .accessibilityLabel(L("Undo Writing"))

            Button {
                ink.redo(on: surface)
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .disabled(!sheet.canRedo)
            .accessibilityLabel(L("Redo Writing"))

            Button {
                ink.clear(surface)
            } label: {
                Image(systemName: "trash")
            }
            .disabled(sheet.isEmpty)
            .accessibilityLabel(L("Clear Writing"))
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.textSecondary)
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
        .amgiMaterial(.light, in: Capsule())
        .padding(.vertical, AmgiSpacing.xs)
    }
}

private struct InkSwatch: View {
    let color: InkColor
    let isSelected: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        Circle()
            .fill(color == .black ? palette.textPrimary : Color(uiColor: color.uiColor))
            .frame(width: 20, height: 20)
            .padding(4)
            .overlay {
                Circle().strokeBorder(isSelected ? palette.textPrimary : Color.clear, lineWidth: 2)
            }
            .contentShape(Circle())
    }
}

private extension InkColor {
    var label: String {
        switch self {
        case .black: L("Black Pen")
        case .blue: L("Blue Pen")
        case .red: L("Red Pen")
        case .green: L("Green Pen")
        }
    }
}

/// The blank page beside (or below) the card.
struct InkPagePanel: View {
    let ink: InkModel

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            InkToolbar(ink: ink, surface: .page)
            InkCanvas(ink: ink, surface: .page, state: ink.canvasState(for: .page))
        }
        .background(palette.surface)
    }
}
