//
//  PenOptions.swift
//  Handwriting
//

import SwiftUI
import Theme
import UIKit

/// One pen of the bar: its kind, its colour and how thick it writes.
struct PenOptions: View {
    let box: PenBox
    let id: Pen.ID
    let onDone: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        if let pen = box.pen(id) {
            VStack(spacing: AmgiSpacing.lg) {
                PenLine(pen: pen)
                    .frame(height: 56)
                    .frame(maxWidth: .infinity)
                    .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.small))
                kinds(pen)
                colours(pen)
                thickness(pen)
                order(pen)
            }
            .padding(AmgiSpacing.lg)
            .frame(width: 344)
            .presentationCompactAdaptation(.popover)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("pens.options")
        }
    }

    private func kinds(_ pen: Pen) -> some View {
        HStack(spacing: 0) {
            ForEach(Pen.Kind.allCases) { kind in
                let isChosen = kind == pen.kind
                Button { change(pen) { $0.become(kind) } } label: {
                    VStack(spacing: AmgiSpacing.xs) {
                        PenPicture(look: .pen(kind), colour: colour(kind == pen.kind ? pen.colour : kind.colours[0].hex))
                            .frame(height: 46, alignment: .top)
                            .clipped()
                        Circle()
                            .fill(isChosen ? palette.accentFill : .clear)
                            .frame(width: 6, height: 6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(kind.title)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("pens.kind.\(kind.rawValue)")
            }
        }
        .overlay(alignment: .bottom) {
            Text(pen.kind.title)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .offset(y: AmgiSpacing.lg)
        }
        .padding(.bottom, AmgiSpacing.md)
    }

    private func colours(_ pen: Pen) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 6), spacing: 0) {
            ForEach(pen.kind.colours) { one in
                let isChosen = one.hex == pen.colour
                Button { change(pen) { $0.colour = one.hex } } label: {
                    Circle()
                        .fill(colour(one.hex))
                        .frame(width: 30, height: 30)
                        .overlay { Circle().strokeBorder(palette.separator, lineWidth: 1) }
                        .padding(4)
                        .overlay { if isChosen { Circle().strokeBorder(palette.accentFill, lineWidth: 2.5) } }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(one.name)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("pens.colour.\(one.hex)")
            }
            ColorPicker(L("Another Colour"), selection: Binding(get: { colour(pen.colour) }, set: { new in
                change(pen) { $0.colour = UIColor(new).amgiHexString() }
            }), supportsOpacity: false)
                .labelsHidden()
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private func thickness(_ pen: Pen) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Circle().frame(width: 5, height: 5)
            Slider(value: Binding(get: { pen.width }, set: { new in change(pen) { $0.width = new } }), in: pen.kind.widths)
                .accessibilityLabel(L("Thickness"))
                .accessibilityIdentifier("pens.width")
            Circle().frame(width: 18, height: 18)
        }
        .foregroundStyle(palette.textSecondary)
    }

    private func order(_ pen: Pen) -> some View {
        HStack(spacing: 0) {
            action(L("To the Left"), "arrow.left") { box.move(pen.id, by: -1) }
                .disabled(box.pens.first?.id == pen.id)
            action(L("To the Right"), "arrow.right") { box.move(pen.id, by: 1) }
                .disabled(box.pens.last?.id == pen.id)
            Spacer()
            action(L("Take Out"), "minus.circle") {
                onDone()
                box.remove(pen.id)
            }
            .disabled(box.pens.count == 1)
            .accessibilityIdentifier("pens.remove")
        }
    }

    private func action(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: AmgiSpacing.xs) {
                Image(systemName: symbol)
                if symbol == "minus.circle" { Text(title) }
            }
            .amgiFont(.body)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(title)
    }

    private func change(_ pen: Pen, _ edit: (inout Pen) -> Void) {
        var new = pen
        edit(&new)
        box.change(new)
    }

    private func colour(_ hex: String) -> Color { Color(uiColor: UIColor(amgiHex: hex) ?? .black) }
}

/// How the pen writes.
private struct PenLine: View {
    let pen: Pen

    var body: some View {
        Canvas { context, size in
            var line = Path()
            line.move(to: CGPoint(x: 28, y: size.height * 0.62))
            line.addCurve(
                to: CGPoint(x: size.width - 28, y: size.height * 0.42),
                control1: CGPoint(x: size.width * 0.36, y: -size.height * 0.35), control2: CGPoint(x: size.width * 0.6, y: size.height * 1.4)
            )
            context.opacity = pen.kind == .marker ? 0.6 : 1
            context.stroke(
                line, with: .color(Color(uiColor: pen.uiColor)),
                style: StrokeStyle(lineWidth: min(pen.width, 34), lineCap: pen.kind == .marker ? .square : .round, lineJoin: .round)
            )
        }
        .accessibilityHidden(true)
    }
}

struct EraserOptions: View {
    let box: PenBox

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            Picker(L("What it takes away"), selection: value(\.takesLines)) {
                Text("Whole Lines", bundle: .module).tag(true)
                Text("Only Where I Touch", bundle: .module).tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .accessibilityIdentifier("pens.eraser.kind")
            if !box.eraser.takesLines {
                HStack(spacing: AmgiSpacing.md) {
                    Circle().strokeBorder(palette.textSecondary, lineWidth: 1.5).frame(width: 10, height: 10)
                    Slider(value: value(\.width), in: Eraser.widths)
                        .accessibilityLabel(L("Size"))
                    Circle().strokeBorder(palette.textSecondary, lineWidth: 1.5).frame(width: 24, height: 24)
                }
                .foregroundStyle(palette.textSecondary)
            }
            Toggle(L("Then Back to the Pen"), isOn: value(\.givesBackPen))
                .accessibilityIdentifier("pens.eraser.back")
        }
        .padding(AmgiSpacing.lg)
        .frame(width: 344)
        .presentationCompactAdaptation(.popover)
    }

    private func value<Value>(_ part: WritableKeyPath<Eraser, Value>) -> Binding<Value> {
        Binding(get: { box.eraser[keyPath: part] }, set: {
            var new = box.eraser
            new[keyPath: part] = $0
            box.change(new)
        })
    }
}
