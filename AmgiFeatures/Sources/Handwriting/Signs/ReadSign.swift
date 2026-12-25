//
//  ReadSign.swift
//  Handwriting
//

import Foundation

/// One sign of a formula as a reader found it: a letter, a digit or a command
/// of LaTeX.
package struct ReadSign: Codable, Hashable, Sendable {
    package var text: String
    /// From 0 to 1.
    package var sureness: Double
    /// What else it could be, the likeliest first.
    package var others: [String]

    package init(_ text: String, sureness: Double = 1, others: [String] = []) {
        self.text = text
        self.sureness = sureness
        self.others = others
    }

    /// Worth a look.
    package var isUnsure: Bool { sureness < Self.sure && isVisible }
    static let sure = 0.7

    /// Letters, digits and signs. Braces and commands like `\frac` only say
    /// where something stands.
    package var isVisible: Bool { TeXSigns.isVisible(text) }

    /// All that someone can choose from, without what it is now.
    package var choices: [String] {
        var found: [String] = []
        for one in others + Lookalikes.of(text) where one != text && !found.contains(one) && TeXSigns.isVisible(one) { found.append(one) }
        return found
    }
}

package extension [ReadSign] {
    var tex: String { TeXSigns.joined(map(\.text)) }
}

/// Signs that look the same in quick writing.
enum Lookalikes {
    private static let groups: [[String]] = [
        ["p", "\\rho", "P", "\\varphi"], ["v", "\\nu", "u", "V", "r"], ["\\tau", "T", "r", "t"], ["\\theta", "0", "\\Theta", "O", "\\phi"],
        ["a", "\\alpha", "\\propto", "d", "9"], ["w", "\\omega", "W", "\\varpi"], ["x", "\\times", "\\chi", "X"],
        ["\\gamma", "y", "r", "\\Upsilon"], ["\\epsilon", "\\varepsilon", "\\in", "e", "E", "z"], ["\\beta", "B", "\\mathbb{B}", "\\ss"],
        ["\\lambda", "x", "\\wedge", "h"], ["\\mu", "u", "M", "n"], ["\\pi", "n", "\\Pi", "\\mathbb{T}"], ["\\sigma", "o", "6", "\\delta"],
        ["\\eta", "n", "y"], ["\\zeta", "\\xi", "3", "z"], ["\\kappa", "k", "K"], ["\\phi", "\\varphi", "\\emptyset", "\\Phi"],
        ["\\psi", "\\Psi", "4"], ["\\Delta", "A", "\\triangle", "\\nabla"], ["\\nabla", "V", "\\Delta", "\\triangledown"],
        ["1", "l", "|", "i", "7"], ["0", "o", "O", "\\theta"], ["2", "z", "Z", "\\alpha"], ["5", "s", "S"], ["8", "B", "g"], ["9", "g", "q", "a"],
        ["6", "b", "\\sigma"], ["3", "\\xi", "z"], ["4", "y", "A"], ["7", "1", "T"], ["b", "6", "h", "l"], ["c", "C", "(", "e"], ["d", "a", "\\partial", "\\delta"],
        ["e", "c", "l", "\\epsilon"], ["f", "F", "\\int", "t"], ["g", "9", "q", "y"], ["h", "n", "b", "\\hbar"], ["i", "j", "l", "1"],
        ["j", "i", "J", "g"], ["k", "K", "\\kappa", "h"], ["l", "1", "e", "\\ell"], ["m", "n", "M", "w"], ["n", "h", "m", "\\eta"],
        ["o", "0", "O", "\\sigma"], ["q", "9", "g", "a"], ["r", "v", "\\gamma", "n"], ["s", "S", "5", "\\delta"], ["t", "+", "\\tau", "f"],
        ["u", "v", "\\mu", "U"], ["y", "\\gamma", "g", "Y"], ["z", "2", "Z", "\\zeta"], ["E", "\\mathbb{E}", "\\epsilon", "\\Sigma"],
        ["R", "\\mathbb{R}", "\\mathcal{R}", "k"], ["N", "\\mathbb{N}", "\\mathcal{N}", "n"], ["L", "\\mathcal{L}", "l", "<"], ["D", "\\mathcal{D}", "O", "\\partial"],
        ["\\partial", "d", "\\delta", "2"], ["\\delta", "\\sigma", "s", "\\partial"], ["\\sum", "\\Sigma", "\\Xi", "E"], ["\\int", "\\smallint", "f", "S"],
        ["\\leq", "<", "\\subseteq", "\\le"], ["\\geq", ">", "\\supseteq"], ["\\in", "\\epsilon", "E", "\\subset"], ["\\subset", "c", "\\subseteq", "\\in"],
        [",", "'", "\\cdot", "."], [".", ",", "\\cdot"], ["\\cdot", ".", ",", "*"], ["=", "\\equiv", "\\approx", "z"], ["-", "\\sim", "\\cdot", "="],
        ["+", "t", "\\pm", "4"], ["\\sim", "\\approx", "-", "\\simeq"], ["\\approx", "\\sim", "="], ["\\rightarrow", "\\to", "\\mapsto", "\\Rightarrow"],
        ["(", "C", "[", "1"], [")", "]", "1", "\\rangle"], ["[", "(", "1", "\\lceil"], ["]", ")", "1", "\\rceil"], ["|", "1", "l", "\\|"],
        ["\\infty", "\\propto", "\\alpha", "8"], ["\\cup", "U", "\\cap", "v"], ["\\cap", "n", "\\cup"], ["*", "x", "\\star", "\\times"],
        ["\\langle", "<", "("], ["\\rangle", ">", ")"], ["S", "s", "5", "\\mathcal{S}"], ["A", "\\Lambda", "\\mathcal{A}", "4"], ["Q", "\\mathcal{Q}", "O", "a"],
        ["V", "v", "\\vee", "\\mathcal{V}"], ["J", "j", "\\mathcal{J}", "\\int"], ["\\prime", "'", "1", "\\cdot"], ["\\hat", "\\tilde", "\\bar", "\\dot"],
        ["\\bar", "\\hat", "\\tilde", "\\vec"], ["\\tilde", "\\hat", "\\bar", "\\vec"], ["\\vec", "\\bar", "\\hat", "\\tilde"], ["\\dot", "\\bar", "\\hat", "\\ddot"],
    ]

    private static let table = Dictionary(groups.map { ($0[0], Array($0.dropFirst())) }) { first, _ in first }

    static let all = Set(groups.joined())

    static func of(_ sign: String) -> [String] { table[sign] ?? [] }

    static func isPair(_ a: String, _ b: String) -> Bool { of(a).contains(b) || of(b).contains(a) }
}
