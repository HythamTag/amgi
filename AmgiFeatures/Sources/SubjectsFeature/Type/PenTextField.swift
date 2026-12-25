//
//  PenTextField.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import SwiftUI
import Theme
import UI

/// Paper to write on, and below it what the readers see in that. Rows of a
/// form.
struct PenTextField: View {
    let pen: PenText
    let tools: WritingTools
    let height: CGFloat

    @State private var paper = UUID()
    @State private var formula: FormulaSheet.Request?
    @Environment(\.palette) private var palette

    var body: some View {
        PaperCanvas(drawing: pen.ink, tools: tools, width: DerivationPanel.paperWidth) { pen.changed($0) }
            .id(paper)
            .frame(height: height)
            .clipShape(.rect(cornerRadius: AmgiRadius.small))
        if !pen.isEmpty {
            Toggle(L("Turn Into Type"), isOn: Binding(get: { pen.isTyped }, set: { pen.setTyped($0) }))
                .accessibilityIdentifier("pen.type")
            if pen.isTyped { result }
        }
    }

    @ViewBuilder
    private var result: some View {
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
            .frame(height: min(CGFloat(max(maker.lines.count { !$0.isBeside }, 1)) * 56 + 12, 220))
            .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.small))
            .accessibilityIdentifier("pen.typed")
            HStack(spacing: AmgiSpacing.sm) {
                if pen.isReading { ProgressView().controlSize(.small) }
                Text(pen.isReading ? L("Reading…") : advice(maker))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(minHeight: 32)
        }
        .sheet(item: $formula) { FormulaSheet(request: $0) }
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
