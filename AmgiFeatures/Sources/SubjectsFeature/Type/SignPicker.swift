//
//  SignPicker.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// What a sign or a line really is. It opens where someone tapped.
struct SignPicker: View {
    let model: TypeMakerModel
    let touched: TouchedSign
    let onKeys: () -> Void

    @Environment(\.palette) private var palette
    @State private var words = ""
    @State private var again: [PKStroke] = []
    @State private var writesAgain = false
    @State private var isReading = false

    private var line: ReadLine? { model.lines.indices.contains(touched.line) ? model.lines[touched.line] : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            if let line {
                if line.kind == .words { wordsChoice(line) } else if writesAgain { box } else { formulaChoice }
            }
        }
        .padding(AmgiSpacing.lg)
        .frame(width: 320)
        .presentationCompactAdaptation(.popover)
    }

    // MARK: A sign

    @ViewBuilder
    private var formulaChoice: some View {
        if let sign = model.touchedSign {
            Text("Which sign is it?", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AmgiSpacing.sm), count: 4), spacing: AmgiSpacing.sm) {
                ForEach([sign.text] + sign.choices.prefix(7), id: \.self) { choice in
                    let isNow = choice == sign.text
                    Button { model.choose(choice) } label: {
                        Text(TeXSigns.shown(choice))
                            .font(Letters.book.label(size: 26))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(isNow ? palette.accent : palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.control))
                            .overlay {
                                if isNow { RoundedRectangle(cornerRadius: AmgiRadius.control).strokeBorder(palette.accent, lineWidth: 2) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isNow ? .isSelected : [])
                }
            }
            row(L("Write It Again"), "pencil.line") { writesAgain = true }
        } else {
            Text("This line", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
        }
        row(L("Formula Keys"), "function", action: onKeys)
            .accessibilityIdentifier("type.keys")
        row(L("These Are Words"), "textformat") { Task { await model.read(line: touched.line, as: .words) } }
    }

    private func row(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.accent)
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            Text("Write only this sign, large", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
            WritingBox(strokes: $again, colour: PaperTint.white.color(of: model.colour), thickness: 6)
                .frame(height: 180)
                .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
            HStack {
                Button(L("Clear")) { again = [] }
                    .disabled(again.isEmpty)
                Spacer()
                Button(L("Done")) {
                    isReading = true
                    Task {
                        await model.readAgain(again)
                        isReading = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(again.isEmpty || isReading)
            }
            .frame(minHeight: 44)
        }
    }

    // MARK: Words

    @ViewBuilder
    private func wordsChoice(_ line: ReadLine) -> some View {
        Text("What does it say?", bundle: .module)
            .amgiFont(.bodyEmphasis)
            .foregroundStyle(palette.textPrimary)
        TextField(L("Words"), text: $words, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(1...4)
            .onAppear { words = line.words }
            .accessibilityIdentifier("type.words")
        HStack {
            Button(L("This Is a Formula")) { Task { await model.read(line: touched.line, as: .formula) } }
            Spacer()
            Button(L("Done")) { model.setWords(words) }
                .buttonStyle(.borderedProminent)
                .disabled(words.allSatisfy(\.isWhitespace))
        }
        .frame(minHeight: 44)
    }
}
