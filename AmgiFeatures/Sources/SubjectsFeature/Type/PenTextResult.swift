//
//  PenTextResult.swift
//  SubjectsFeature
//

import AppShared
import Foundation
import Handwriting
import SwiftUI
import Theme
import UI

/// What the readers see in someone's writing. A tap on a sign changes it.
struct PenTextResult: View {
    let pen: PenText
    /// Below the paper that it was written on, or a page of its own.
    var isStrip = false

    @State private var formula: FormulaSheet.Request?
    @Environment(\.palette) private var palette
    @Environment(\.pageColour) private var pageColour

    var body: some View {
        Group {
            if let maker = pen.maker, !maker.lines.isEmpty {
                typed(maker)
            } else if !pen.isReading, let problem = pen.maker?.error {
                Label(problem, systemImage: "exclamationmark.triangle").modifier(quiet)
            } else if isStrip, !pen.isBusy {
                Text("It becomes type here when your pen rests.", bundle: .module).modifier(quiet)
            } else {
                HStack(spacing: AmgiSpacing.sm) {
                    ProgressView().controlSize(.small)
                    Text("Reading…", bundle: .module)
                }
                .modifier(quiet)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: paper.color))
        .sheet(item: $formula) { FormulaSheet(request: $0) }
    }

    private var paper: PaperTint { pageColour.tint }
    private var quiet: Quiet { Quiet(isStrip: isStrip, paper: paper) }

    /// As the paper around it, whatever the theme.
    private struct Quiet: ViewModifier {
        let isStrip: Bool
        let paper: PaperTint

        func body(content: Content) -> some View {
            content
                .amgiFont(.caption)
                .foregroundStyle(Color(uiColor: paper.color(of: PaperInk.word)))
                .padding(.horizontal, AmgiSpacing.md)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isStrip ? .leading : .center)
        }
    }

    private func typed(_ maker: TypeMakerModel) -> some View {
        let layout = isStrip ? AnyLayout(HStackLayout(spacing: AmgiSpacing.sm)) : AnyLayout(VStackLayout(spacing: AmgiSpacing.sm))
        return layout {
            TypedLinesView(lines: maker.lines, open: maker.touched, look: TypedLinesView.Look(
                letters: .usual, size: 20, ink: Color(uiColor: paper.color(of: PaperInk.word)), mark: palette.warning, accent: palette.accent
            )) { maker.touched = $0 }
            .popover(item: Binding(get: { maker.touched }, set: { maker.touched = $0 }), attachmentAnchor: .rect(.rect(maker.touched?.rect ?? .zero))) { touched in
                SignPicker(model: maker, touched: touched) { editFormula(touched.line, in: maker) }
                    .letsGoAtOnce()
            }
            .accessibilityIdentifier("pen.typed")
            beside(maker)
        }
    }

    @ViewBuilder
    private func beside(_ maker: TypeMakerModel) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            if pen.isBusy || (!isStrip && pen.isReading) { ProgressView().controlSize(.small) }
            if !isStrip { Text(pen.isReading ? L("Reading…") : advice(maker)) }
            if !pen.isReading {
                if !isStrip { Spacer(minLength: 0) }
                if let question = maker.question {
                    KnownFormulaButton(question.formulas) { maker.pick($0) }
                } else if isStrip, maker.isEmpty || maker.unsureCount > 0 {
                    Text(maker.isEmpty ? L("Not clear") : L("Tap a marked sign to change it.")).frame(maxWidth: 130)
                }
            }
        }
        .amgiFont(.caption)
        .foregroundStyle(Color(uiColor: paper.color(of: PaperInk.word)))
        .frame(minHeight: 44)
        .padding(.horizontal, isStrip ? AmgiSpacing.sm : AmgiSpacing.lg)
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
            formula = FormulaSheet.Request(tex: tex, ink: maker.ink(line: line)) { tex, _ in maker.setTeX(tex, line: line) }
        }
    }
}
