//
//  FormulaPanel.swift
//  BrowseFeature
//

import AppShared
import Foundation
import Handwriting
package import SwiftUI
import Theme
import UI
import UIKit

/// A key that writes a piece of LaTeX.
struct FormulaKey: Hashable, Identifiable {
    /// Stands for the place of the cursor, or of the chosen text.
    static let place: Character = "□"

    let title: String
    let tex: String
    let name: String
    var id: String { title }

    static let all: [FormulaKey] = [
        .init(title: "a/b", tex: "\\frac{□}{}", name: "Fraction"),
        .init(title: "x²", tex: "^{□}", name: "Raised"),
        .init(title: "x₁", tex: "_{□}", name: "Lowered"),
        .init(title: "√", tex: "\\sqrt{□}", name: "Root"),
        .init(title: "Σ", tex: "\\sum_{□}^{}", name: "Sum"),
        .init(title: "∏", tex: "\\prod_{□}^{}", name: "Product"),
        .init(title: "∫", tex: "\\int_{□}^{}", name: "Integral"),
        .init(title: "∇", tex: "\\nabla", name: "Nabla"),
        .init(title: "∂", tex: "\\partial", name: "Partial"),
        .init(title: "𝔼[ ]", tex: "\\mathbb{E}\\left[□\\right]", name: "Expected value"),
        .init(title: "x̂", tex: "\\hat{□}", name: "Hat"),
        .init(title: "x̄", tex: "\\bar{□}", name: "Bar"),
        .init(title: "ẋ", tex: "\\dot{□}", name: "Dot"),
        .init(title: "𝐱", tex: "\\mathbf{□}", name: "Bold"),
        .init(title: "( )", tex: "\\left(□\\right)", name: "Round brackets"),
        .init(title: "[ ]", tex: "\\left[□\\right]", name: "Square brackets"),
        .init(title: "‖ ‖", tex: "\\left\\|□\\right\\|", name: "Length"),
        .init(title: "matrix", tex: "\\begin{pmatrix} □ & \\\\ & \\end{pmatrix}", name: "Matrix"),
        .init(title: "cases", tex: "\\begin{cases} □ & \\\\ & \\end{cases}", name: "Cases"),
        .init(title: "α", tex: "\\alpha", name: "Alpha"),
        .init(title: "β", tex: "\\beta", name: "Beta"),
        .init(title: "γ", tex: "\\gamma", name: "Gamma"),
        .init(title: "δ", tex: "\\delta", name: "Delta"),
        .init(title: "ε", tex: "\\epsilon", name: "Epsilon"),
        .init(title: "θ", tex: "\\theta", name: "Theta"),
        .init(title: "λ", tex: "\\lambda", name: "Lambda"),
        .init(title: "μ", tex: "\\mu", name: "Mu"),
        .init(title: "π", tex: "\\pi", name: "Pi"),
        .init(title: "σ", tex: "\\sigma", name: "Sigma"),
        .init(title: "φ", tex: "\\phi", name: "Phi"),
        .init(title: "ω", tex: "\\omega", name: "Omega"),
        .init(title: "∞", tex: "\\infty", name: "Infinity"),
        .init(title: "≤", tex: "\\le", name: "Less or equal"),
        .init(title: "≥", tex: "\\ge", name: "Greater or equal"),
        .init(title: "≠", tex: "\\ne", name: "Not equal"),
        .init(title: "≈", tex: "\\approx", name: "About equal"),
        .init(title: "∈", tex: "\\in", name: "Element of"),
        .init(title: "·", tex: "\\cdot", name: "Times"),
        .init(title: "→", tex: "\\to", name: "Arrow"),
        .init(title: "log", tex: "\\log", name: "Logarithm"),
        .init(title: "max", tex: "\\max_{□}", name: "Maximum"),
        .init(title: "argmax", tex: "\\arg\\max_{□}", name: "Argument of the maximum"),
    ]

    /// Writes the key into `text`.
    /// - Returns: the new text and the place of the cursor in it, as a
    ///   number of characters.
    func write(into text: String, at range: Range<String.Index>) -> (text: String, cursor: Int) {
        let chosen = String(text[range])
        let head = String(text[..<range.lowerBound])
        let tail = String(text[range.upperBound...])
        let parts = tex.split(separator: Self.place, maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2 {
            let start = head + parts[0] + chosen
            // With text inside, the cursor goes on to the next free place.
            let end = parts[1]
            var cursor = start.count
            if !chosen.isEmpty, let next = end.range(of: "{}") {
                cursor += end.distance(from: end.startIndex, to: next.lowerBound) + 1
            } else if !chosen.isEmpty {
                cursor += end.count
            }
            return (start + end + tail, cursor)
        }
        // "\pi" and "x" would run together into "\pix".
        let gap = tail.first.map { $0.isLetter } ?? true ? " " : ""
        let start = head + tex + gap
        return (start + tail, start.count)
    }

    /// The keyboard makes quotes and dashes pretty. LaTeX wants them plain.
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
            .replacingOccurrences(of: "—", with: "--")
            .replacingOccurrences(of: "–", with: "-")
    }
}

/// A paper to write the formula on, or LaTeX with a row of keys for what is hard
/// to type.
package struct FormulaField: View {
    enum Way: String {
        case hand, keys

        /// On an iPad the pen is at hand. The way that was used last wins, and a
        /// formula that is there already has something to correct.
        static func first(for tex: String, last: String?, isPad: Bool) -> Way {
            guard tex.allSatisfy(\.isWhitespace) else { return .keys }
            return last.flatMap(Way.init) ?? (isPad ? .hand : .keys)
        }
    }

    private static let lastKey = "formula.way"

    @Binding private var tex: String
    @State private var way: Way
    @State private var written: ReadLine?

    @Environment(\.palette) private var palette
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    package init(tex: Binding<String>) {
        _tex = tex
        _way = State(initialValue: Way.first(
            for: tex.wrappedValue, last: UserDefaults.standard.string(forKey: Self.lastKey), isPad: UIDevice.current.userInterfaceIdiom == .pad
        ))
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            Picker(L("How to write it"), selection: Binding(get: { way }, set: change)) {
                Text("By Hand", bundle: .module).tag(Way.hand)
                Text("Keys", bundle: .module).tag(Way.keys)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("formula.way")
            // Beside the pen it is only there to correct what was read.
            if way == .keys || !tex.isEmpty { field }
            switch way {
            case .keys: keys
            case .hand: FormulaByHand(tex: $tex, written: $written)
            }
        }
        // The keyboard would cover the paper.
        .task(id: way) { isFocused = way == .keys }
        .onDisappear(perform: learn)
    }

    private var field: some View {
        TextField(L("LaTeX, for example x^2"), text: Binding(get: { tex }, set: { tex = FormulaKey.plain($0) }), selection: $selection, axis: .vertical)
            .lineLimit(1...4)
            .amgiFont(.body)
            .monospaced()
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .keyboardType(.asciiCapable)
            .focused($isFocused)
            .padding(AmgiSpacing.md)
            .background(palette.background, in: .rect(cornerRadius: AmgiRadius.control))
            .accessibilityIdentifier("formula.tex")
    }

    private func change(_ new: Way) {
        way = new
        UserDefaults.standard.set(new.rawValue, forKey: Self.lastKey)
    }

    /// Whatever was changed after the reading is a correction.
    private func learn() {
        guard ReaderSettings.learns, var line = written, !tex.isEmpty else { return }
        line.signs = TeXSigns.split(tex).map { ReadSign($0) }
        try? LearnedStore.shared.learn(from: line)
    }

    private var keys: some View {
        ScrollView(.horizontal) {
            LazyHGrid(rows: [GridItem(.fixed(44)), GridItem(.fixed(44))], spacing: AmgiSpacing.sm) {
                ForEach(FormulaKey.all) { key in
                    Button { write(key) } label: {
                        Text(key.title)
                            .amgiFont(.body)
                            .foregroundStyle(palette.textPrimary)
                            .padding(.horizontal, AmgiSpacing.sm)
                            .frame(minWidth: 48, minHeight: 44)
                            .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.small))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(key.name)
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 96)
    }

    private func write(_ key: FormulaKey) {
        let text = tex
        var range = text.endIndex..<text.endIndex
        if case .selection(let chosen) = selection?.indices,
           chosen.lowerBound <= text.endIndex, chosen.upperBound <= text.endIndex {
            range = chosen
        }
        let result = key.write(into: text, at: range)
        tex = result.text
        selection = TextSelection(insertionPoint: result.text.index(result.text.startIndex, offsetBy: result.cursor))
        isFocused = true
    }
}

/// What is wrong in a half typed formula.
package struct FormulaProblem: View {
    private let text: String

    @Environment(\.palette) private var palette

    package init(_ text: String) { self.text = text }

    package var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .amgiFont(.caption)
            .foregroundStyle(palette.danger)
            .lineLimit(2)
    }
}

/// Changes one formula. The card above shows every change at once.
struct FormulaPanel: View {
    let page: CardEditorPage
    let formula: CardEditorPage.Formula

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            HStack {
                Text("Formula", bundle: .module).amgiFont(.cardTitle)
                Spacer()
                Button(L("Delete Formula"), systemImage: "trash", role: .destructive) { page.deleteFormula() }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                Button(L("Done")) { page.closeFormula() }
                    .buttonStyle(.amgiProminent)
                    .accessibilityIdentifier("formula.done")
            }
            if let error = page.formulaError { FormulaProblem(error) }
            FormulaField(tex: Binding(
                get: { formula.tex }, set: { page.change(.init(tex: $0, isBlock: formula.isBlock)) }
            ))
            Toggle(L("On Its Own Line"), isOn: Binding(
                get: { formula.isBlock }, set: { page.change(.init(tex: formula.tex, isBlock: $0)) }
            ))
            .amgiFont(.body)
        }
        .padding(AmgiSpacing.lg)
        .background(palette.surface)
        .overlay(alignment: .top) { Divider() }
    }
}
