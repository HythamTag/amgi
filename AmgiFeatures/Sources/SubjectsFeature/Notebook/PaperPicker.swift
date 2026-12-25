//
//  PaperPicker.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UIKit

/// The corner of a page, large enough to see its lines.
struct PaperPreview: View {
    let paper: Paper
    /// How much of the width of a page is shown.
    var part: CGFloat = 0.35

    var body: some View {
        Canvas { context, size in
            guard size.width > 0 else { return }
            let scale = size.width / (PaperLayout.pageWidth * part)
            let visible = CGRect(x: 0, y: 0, width: size.width / scale, height: size.height / scale)
            context.withCGContext { target in
                UIGraphicsPushContext(target)
                defer { UIGraphicsPopContext() }
                target.scaleBy(x: scale, y: scale)
                PaperPrint(paper, size: DocumentExport.sheet).draw(in: target, on: paper.tint, visible: visible)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A picture with its name below. The chosen one has a frame.
struct PaperTile<Picture: View>: View {
    let title: String
    let isChosen: Bool
    let height: CGFloat
    let action: () -> Void
    @ViewBuilder let picture: Picture

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            VStack(spacing: AmgiSpacing.xs) {
                picture
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: AmgiRadius.small))
                    .overlay {
                        RoundedRectangle(cornerRadius: AmgiRadius.small)
                            .strokeBorder(isChosen ? palette.accent : palette.border, lineWidth: isChosen ? 2.5 : 1)
                    }
                Text(title)
                    .amgiFont(isChosen ? .captionBold : .caption)
                    .foregroundStyle(isChosen ? palette.accent : palette.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Pattern, colour and distance of the lines.
struct PaperPicker: View {
    @Binding var paper: Paper
    var patterns = PaperPattern.allCases

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: AmgiSpacing.md, alignment: .top), count: 3), spacing: AmgiSpacing.md) {
                ForEach(patterns) { pattern in
                    PaperTile(title: pattern.label, isChosen: paper.pattern == pattern, height: 68) {
                        paper.choose(pattern)
                    } picture: {
                        PaperPreview(paper: preview(pattern))
                    }
                    .accessibilityIdentifier("paper.pattern.\(pattern.rawValue)")
                }
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                title(L("Colour of the Page"))
                colours
            }
            Stepper {
                LabeledContent(L("Distance of the Lines")) {
                    Text("\(paper.distance.formatted(.number.precision(.fractionLength(0...1)))) mm", bundle: .module)
                        .monospacedDigit()
                }
                .amgiFont(.body)
                .foregroundStyle(palette.textPrimary)
            } onIncrement: {
                paper.changeDistance(by: 1)
            } onDecrement: {
                paper.changeDistance(by: -1)
            }
            .disabled(paper.pattern == .empty)
            .accessibilityIdentifier("paper.distance")
        }
    }

    private func preview(_ pattern: PaperPattern) -> Paper {
        var shown = paper
        shown.template = nil
        shown.choose(pattern)
        return shown
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .amgiFont(.captionBold)
            .foregroundStyle(palette.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Colour

    private var colours: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 0)], alignment: .leading, spacing: AmgiSpacing.xs) {
            ForEach(PaperTint.presets, id: \.self) { tint in
                Button { paper.tint = tint } label: {
                    Circle()
                        .fill(Color(uiColor: tint.color))
                        .frame(width: 32, height: 32)
                        .overlay {
                            Circle().strokeBorder(palette.border, lineWidth: 1)
                        }
                        .overlay {
                            if paper.tint == tint { Circle().stroke(palette.accent, lineWidth: 2.5).padding(-4) }
                        }
                        .frame(width: 40, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tint.label)
                .accessibilityAddTraits(paper.tint == tint ? .isSelected : [])
                .accessibilityIdentifier("paper.colour.\(tint.hex)")
            }
            ColorPicker(L("Own Colour"), selection: Binding(
                get: { Color(uiColor: paper.tint.color) },
                set: { paper.tint = PaperTint(UIColor($0)) }
            ), supportsOpacity: false)
            .labelsHidden()
            .frame(width: 40, height: 44)
        }
    }
}

extension PaperTint {
    var label: String {
        switch self {
        case .white: L("White")
        case .cream: L("Cream")
        case .grey: L("Grey")
        case .blue: L("Blue")
        case .green: L("Green")
        case .pink: L("Pink")
        case .black: L("Black")
        default: L("Own Colour")
        }
    }
}
