//
//  Unfinished.swift
//  Handwriting
//

import Foundation

extension [String] {
    /// The signs of a formula that nobody would end like this: with a "=", an
    /// open bracket, or nothing under the bar of a fraction.
    var isUnfinished: Bool {
        guard let last = last(where: TeXSigns.isVisible) else { return false }
        if Self.wantMore.contains(last) { return true }
        if count(where: Self.opening.contains) > count(where: Self.closing.contains) { return true }
        return zip(self, dropFirst()).contains { $0 == "{" && $1 == "}" }
    }

    private static let wantMore: Set<String> = [
        "=", "+", "-", "\\pm", "\\mp", "\\cdot", "\\times", "\\div", "/", "<", ">", "\\leq", "\\geq", "\\le", "\\ge", "\\approx", "\\sim", "\\simeq", "\\equiv",
        "\\neq", "\\ne", "\\propto", "\\leftarrow", "\\rightarrow", "\\to", "\\gets", "\\mapsto", "\\Rightarrow", "\\Leftrightarrow", "\\in", "\\subset",
        "\\subseteq", "\\cup", "\\cap", "\\wedge", "\\vee", "\\sum", "\\prod", "\\int", "\\log", "\\ln", "\\sin", "\\cos", "\\tan", "\\lim", "\\partial", "\\nabla",
        "\\forall", "\\exists", ",", "|=",
    ]
    private static let opening: Set<String> = ["(", "[", "\\{", "\\langle", "\\lfloor", "\\lceil"]
    private static let closing: Set<String> = [")", "]", "\\}", "\\rangle", "\\rfloor", "\\rceil"]
}
