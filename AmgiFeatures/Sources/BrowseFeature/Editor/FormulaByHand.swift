//
//  FormulaByHand.swift
//  BrowseFeature
//

import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// Writes a formula with the pen instead of with keys.
struct FormulaByHand: View {
    @Binding var tex: String
    /// What was read, to learn from it at the end.
    @Binding var written: ReadLine?

    @Environment(\.palette) private var palette
    @State private var strokes: [PKStroke] = []
    @State private var isReading = false
    @State private var problem: String?
    /// Formulas of the cards that it could be.
    @State private var guesses: [String] = []

    /// How long the pen rests before the app reads.
    private static let rest = Duration.seconds(1)

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            WritingBox(strokes: $strokes, colour: PaperTint.white.color(of: .blue))
                .frame(height: 180)
                .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
                .overlay {
                    if strokes.isEmpty {
                        Text("Write your formula here", bundle: .module)
                            .foregroundStyle(Color(uiColor: PaperTint.white.color(of: .word)))
                            .allowsHitTesting(false)
                    }
                }
            HStack(spacing: AmgiSpacing.sm) {
                Button(L("Write Again")) {
                    strokes = []
                    written = nil
                }
                .disabled(strokes.isEmpty)
                Spacer(minLength: AmgiSpacing.sm)
                if isReading {
                    ProgressView()
                } else {
                    if !guesses.isEmpty, let written, tex == written.signs.tex { KnownFormulaButton(guesses, onPick: take) }
                    unsureSigns
                }
            }
            .frame(minHeight: 44)
            if let problem { FormulaProblem(problem) }
        }
        .task(id: strokes.count) { await read() }
    }

    /// Tapping one shows what else it could be.
    @ViewBuilder
    private var unsureSigns: some View {
        if let written, tex == written.signs.tex {
            let places = written.signs.indices.filter { written.signs[$0].isUnsure }.prefix(4)
            if !places.isEmpty {
                Text("Is this right?", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            ForEach(places, id: \.self) { place in
                let sign = written.signs[place]
                Menu {
                    ForEach(sign.choices.prefix(8), id: \.self) { choice in
                        Button(TeXSigns.shown(choice)) { choose(choice, at: place) }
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

    private func take(_ known: String) {
        guesses = []
        written = written?.corrected(known)
        tex = written?.signs.tex ?? known
    }

    private func choose(_ text: String, at place: Int) {
        guard var line = written else { return }
        line.signs[place] = ReadSign(text)
        written = line
        tex = line.signs.tex
    }

    private func read() async {
        guard !strokes.isEmpty else { return }
        try? await Task.sleep(for: Self.rest)
        guard !Task.isCancelled else { return }
        isReading = true
        defer { isReading = false }
        do {
            let line = try await WritingReader().read(ReadLine(strokes: InkStroke.strokes(of: strokes)), as: .formula)
            // Someone writes on: the next answer has it all.
            guard !Task.isCancelled else { return }
            problem = line.isEmpty ? L("Nothing was found. Write it a little larger.") : nil
            guard !line.isEmpty else { return }
            written = line
            tex = line.signs.tex
            guesses = line.guesses(among: KnownFormulaStore.shared.formulas)
        } catch is CancellationError {
        } catch {
            problem = error.localizedDescription
        }
    }
}
