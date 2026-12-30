//
//  PenPaper.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import SwiftUI
import Theme
import UI

/// A white sheet with its name above.
struct PaperBox<Content: View, Beside: View>: View {
    let title: String
    @ViewBuilder var content: Content
    /// At the end of the line with the name.
    @ViewBuilder var beside: Beside

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack(spacing: AmgiSpacing.md) {
                Text(title)
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                beside
            }
            .frame(minHeight: 32)
            let shape = RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity)
                .background(palette.surfaceElevated)
                .clipShape(shape)
                .overlay { shape.strokeBorder(palette.border, lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

/// Paper to write on, and below it the type that it becomes. Both have their
/// place from the start, so nothing moves while someone writes. Never inside a
/// list: that is no place for a pencil.
struct PenPaper: View {
    let title: String
    let hint: String
    let pen: PenText
    let tools: WritingTools
    /// Of type that can be seen at once.
    var rows = 1

    @Environment(\.palette) private var palette
    @Environment(\.pageColour) private var pageColour

    var body: some View {
        PaperBox(title: title) {
            PaperCanvas(drawing: pen.ink, tools: tools, width: DerivationPanel.paperWidth) { pen.changed($0) }
                .onAppear { pen.tools = tools }
                // The paper reads its ink once.
                .id(ObjectIdentifier(pen))
                .overlay(alignment: .topLeading) {
                    if pen.isEmpty {
                        Text(hint)
                            .amgiFont(.body)
                            .foregroundStyle(Color(uiColor: pageColour.tint.color(of: PaperInk.word)))
                            .padding(AmgiSpacing.md)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            if pen.isTyped {
                Divider()
                PenTextResult(pen: pen, isStrip: true).frame(height: CGFloat(rows) * 56)
            }
        } beside: {
            Toggle(L("Turn Into Type"), isOn: Binding(get: { pen.isTyped }, set: { pen.setTyped($0) }))
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .controlSize(.mini)
                .fixedSize()
                .accessibilityIdentifier("pen.type")
        }
    }
}

/// How someone writes a card or a summary.
struct PenOrKeyboard: View {
    @Binding var kind: CardMakerModel.AnswerKind

    var body: some View {
        Picker(L("Pen or Keyboard"), selection: $kind) {
            Text("Write", bundle: .module).tag(CardMakerModel.AnswerKind.written)
            Text("Type", bundle: .module).tag(CardMakerModel.AnswerKind.typed)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 280)
    }
}
