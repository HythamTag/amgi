//
//  FormulaByHand.swift
//  BrowseFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// Writes a formula with the pens instead of with keys. The paper grows with
/// the writing, and what is read shows up above it.
struct FormulaByHand: View {
    @Binding var tex: String
    let writing: FormulaWriting
    /// As high as there is room, or only as high as it has to be.
    let isTall: Bool

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            // Always there, or the paper would jump below the pen.
            news.frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .leading)
            OpenPaper(ink: writing.ink, tools: writing.tools) { writing.changed(to: $0) }
                .frame(minHeight: 180, maxHeight: isTall ? .infinity : 260)
                .clipShape(.rect(cornerRadius: AmgiRadius.control))
                .overlay { if writing.ink.strokes.isEmpty { hint } }
            PenBar(tools: writing.tools)
        }
    }

    private var hint: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Text("Write your formula here", bundle: .module).amgiFont(.body)
            Text(writing.tools.allowsFinger
                ? L("Scribble over a part to delete it. Two fingers move the paper.") : L("Scribble over a part to delete it. A finger moves the paper."))
                .amgiFont(.caption)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Color(uiColor: PaperTint.white.color(of: .word)))
        .padding(AmgiSpacing.lg)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var news: some View {
        if writing.isReading {
            HStack(spacing: AmgiSpacing.sm) {
                ProgressView()
                Text("Reading…", bundle: .module).amgiFont(.caption).foregroundStyle(palette.textSecondary)
            }
        } else if let problem = writing.problem {
            FormulaProblem(problem)
        } else if let line = writing.line, tex == line.signs.tex {
            HStack(spacing: AmgiSpacing.sm) {
                unsureSigns(of: line)
                Spacer(minLength: 0)
                if !writing.guesses.isEmpty { KnownFormulaButton(writing.guesses) { tex = writing.take($0) } }
            }
        } else {
            Color.clear
        }
    }

    /// Tapping one shows what else it could be.
    @ViewBuilder
    private func unsureSigns(of line: ReadLine) -> some View {
        let places = line.signs.indices.filter { line.signs[$0].isUnsure }.prefix(4)
        if !places.isEmpty {
            Text("Is this right?", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        ForEach(places, id: \.self) { place in
            let sign = line.signs[place]
            Menu {
                ForEach(sign.choices.prefix(8), id: \.self) { choice in
                    Button(TeXSigns.shown(choice)) { if let new = writing.choose(choice, at: place) { tex = new } }
                }
            } label: {
                Text(TeXSigns.shown(sign.text))
                    .font(Letters.book.label(size: 22))
                    .foregroundStyle(palette.textPrimary)
                    .frame(minWidth: 44, minHeight: 44)
                    .overlay { RoundedRectangle(cornerRadius: AmgiRadius.small).strokeBorder(palette.warning, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
            }
            .accessibilityLabel(L("\(TeXSigns.shown(sign.text)), not sure"))
        }
    }
}
