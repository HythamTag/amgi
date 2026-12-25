//
//  PenTextResult.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import SwiftUI
import Theme
import UI

/// What the readers see in someone's writing. A tap on a sign changes it.
struct PenTextResult: View {
    let pen: PenText
    /// Fills the space it gets, or is as tall as its rows.
    var fills = false

    @State private var formula: FormulaSheet.Request?
    @Environment(\.palette) private var palette

    var body: some View {
        if let maker = pen.maker, !maker.lines.isEmpty {
            typed(maker)
        } else if !pen.isReading, let problem = pen.maker?.error {
            Label(problem, systemImage: "exclamationmark.triangle")
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        } else {
            HStack(spacing: AmgiSpacing.md) {
                ProgressView()
                Text("Reading…", bundle: .module).foregroundStyle(palette.textSecondary)
            }
        }
    }

    private func typed(_ maker: TypeMakerModel) -> some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            TypedLinesView(lines: maker.lines, open: maker.touched, look: TypedLinesView.Look(
                letters: .usual, size: 20, ink: Color(uiColor: PaperTint.white.color(of: PaperInk.word)), mark: palette.warning, accent: palette.accent
            )) { maker.touched = $0 }
            .popover(item: Binding(get: { maker.touched }, set: { maker.touched = $0 }), attachmentAnchor: .rect(.rect(maker.touched?.rect ?? .zero))) { touched in
                SignPicker(model: maker, touched: touched) { editFormula(touched.line, in: maker) }
            }
            .frame(height: fills ? nil : height(of: maker))
            .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: fills ? 0 : AmgiRadius.small))
            .accessibilityIdentifier("pen.typed")
            HStack(spacing: AmgiSpacing.sm) {
                if pen.isReading { ProgressView().controlSize(.small) }
                Text(pen.isReading ? L("Reading…") : advice(maker))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
                if !pen.isReading, let question = maker.question { KnownFormulaButton(question.formulas) { maker.pick($0) } }
            }
            .frame(minHeight: 44)
            .padding(.horizontal, fills ? AmgiSpacing.lg : 0)
        }
        .sheet(item: $formula) { FormulaSheet(request: $0) }
    }

    private func height(of maker: TypeMakerModel) -> CGFloat {
        min(CGFloat(max(maker.lines.count { !$0.isBeside }, 1)) * 56 + 12, 220)
    }

    private func advice(_ maker: TypeMakerModel) -> String {
        if maker.isEmpty { return L("Nothing could be read, so it stays as you wrote it.") }
        return maker.unsureCount > 0
            ? L("Tap a marked sign to change it. As long as one is marked, your writing is kept too.") : L("Tap anything that is wrong.")
    }

    private func editFormula(_ line: Int, in maker: TypeMakerModel) {
        let tex = maker.lines[line].signs.tex
        maker.touched = nil
        Task {
            // The popover has to be gone first.
            try? await Task.sleep(for: .milliseconds(400))
            formula = FormulaSheet.Request(tex: tex) { tex, _ in maker.setTeX(tex, line: line) }
        }
    }
}
