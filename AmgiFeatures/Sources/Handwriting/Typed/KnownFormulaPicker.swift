//
//  KnownFormulaPicker.swift
//  Handwriting
//

import AppShared
package import SwiftUI
import Theme

/// Formulas of the cards that look like what was written. A tap takes one.
package struct KnownFormulaPicker: View {
    private let formulas: [String]
    private let onPick: (String) -> Void

    @Environment(\.palette) private var palette

    package init(_ formulas: [String], onPick: @escaping (String) -> Void) {
        self.formulas = formulas
        self.onPick = onPick
    }

    package var body: some View {
        TypedLinesView(
            lines: formulas.map { ReadLine(strokes: [], kind: .formula, signs: TeXSigns.split($0).map { ReadSign($0) }) },
            look: TypedLinesView.Look(
                letters: .book, size: 20, ink: Color(uiColor: PaperTint.white.color(of: PaperInk.word)), mark: palette.warning, accent: palette.accent,
                marksUnsure: false, isChoice: true
            )
        ) { touched in
            if formulas.indices.contains(touched.line) { onPick(formulas[touched.line]) }
        }
        .frame(height: CGFloat(formulas.count) * 62 + 24)
        // Ink is made for paper.
        .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
        .accessibilityIdentifier("formula.known")
    }
}

/// The same behind a button, where there is little room.
package struct KnownFormulaButton: View {
    private let formulas: [String]
    private let onPick: (String) -> Void

    @State private var isOpen = false
    @Environment(\.palette) private var palette

    package init(_ formulas: [String], onPick: @escaping (String) -> Void) {
        self.formulas = formulas
        self.onPick = onPick
    }

    package var body: some View {
        Button(L("Is It One of These?")) { isOpen = true }
            .frame(minHeight: 44)
            .accessibilityIdentifier("formula.known.open")
            .popover(isPresented: $isOpen) {
                VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                    Text("From my cards", bundle: .module)
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.textSecondary)
                    KnownFormulaPicker(formulas) {
                        isOpen = false
                        onPick($0)
                    }
                }
                .padding(AmgiSpacing.lg)
                .frame(minWidth: 320, idealWidth: 420)
                .presentationCompactAdaptation(.popover)
                .letsGoAtOnce()
            }
    }
}
