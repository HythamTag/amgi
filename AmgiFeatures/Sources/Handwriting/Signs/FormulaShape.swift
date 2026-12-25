//
//  FormulaShape.swift
//  Handwriting
//

import Foundation

/// What two ways to write the same formula in LaTeX have in common: no braces,
/// no spaces, no fonts, and one name for each sign.
enum FormulaShape {
    struct Sign: Equatable {
        var text: String
        /// Where it stands in what the shape was made from.
        var place: Int
    }

    static func of(_ signs: [String]) -> [Sign] {
        var shape: [Sign] = []
        for sign in lowFirst(signs.enumerated().map { Sign(text: $0.element, place: $0.offset) }) where !silent.contains(sign.text) {
            for text in plain(sign.text) {
                // x^{\prime} is x'.
                if text == "'", shape.last?.text == "^" { shape.removeLast() }
                shape.append(Sign(text: text, place: sign.place))
            }
        }
        return shape
    }

    private static func plain(_ sign: String) -> [String] {
        if let same = same[sign] { return same }
        if names.contains(sign) { return sign.dropFirst().map(String.init) }
        // \mathbb{E} is E, and \text{if} is i, f.
        if sign.hasPrefix("\\"), !sign.hasPrefix("\\begin"), !sign.hasPrefix("\\end"), sign.hasSuffix("}"), let start = sign.firstIndex(of: "{") {
            return of(TeXSigns.split(String(sign[sign.index(after: start)...].dropLast()))).map(\.text)
        }
        return [sign]
    }

    /// x^2_t is x_t^2.
    private static func lowFirst(_ signs: [Sign]) -> [Sign] {
        var signs = signs, place = 0
        while place < signs.count {
            if signs[place].text == "^", let high = end(of: place, in: signs), high < signs.count, signs[high].text == "_", let low = end(of: high, in: signs) {
                signs.replaceSubrange(place..<low, with: signs[high..<low] + signs[place..<high])
            }
            place += 1
        }
        return signs
    }

    /// Behind the sign or the braces that belong to a "^" or a "_".
    private static func end(of place: Int, in signs: [Sign]) -> Int? {
        guard place + 1 < signs.count else { return nil }
        guard signs[place + 1].text == "{" else { return place + 2 }
        var depth = 0
        for next in (place + 1)..<signs.count {
            if signs[next].text == "{" { depth += 1 }
            if signs[next].text == "}" { depth -= 1 }
            if depth == 0 { return next + 1 }
        }
        return nil
    }

    // MARK: Steps

    /// Someone can write one line of a derivation alone, or one step of
    /// "a = b = c".
    static func steps(of signs: [String]) -> [[String]] {
        let lines = Self.lines(of: signs)
        return (lines.count > 1 ? lines : []) + lines.flatMap(equations)
    }

    /// Without the orders for standing below each other.
    private static func lines(of signs: [String]) -> [[String]] {
        var lines: [[String]] = [[]], inside: [String] = [], depth = 0
        for sign in signs {
            switch sign {
            case let begin where begin.hasPrefix("\\begin{"): inside.append(String(begin.dropFirst(6)))
            case let end where end.hasPrefix("\\end{"): _ = inside.popLast()
            case "{": depth += 1
            case "}": depth -= 1
            default: break
            }
            // A matrix stays whole.
            let isLoose = depth <= 0 && inside.allSatisfy(aligned.contains)
            if isLoose, sign == "\\\\" {
                lines.append([])
            } else if !isLoose || !isOrder(sign) {
                lines[lines.count - 1].append(sign)
            }
        }
        return lines.filter { !$0.isEmpty }
    }

    private static func isOrder(_ sign: String) -> Bool { sign == "&" || aligned.contains { sign == "\\begin" + $0 || sign == "\\end" + $0 } }

    private static let aligned: Set<String> = [
        "{aligned}", "{align}", "{align*}", "{split}", "{gathered}", "{gather}", "{gather*}", "{eqnarray}", "{eqnarray*}", "{equation}", "{equation*}",
    ]

    /// Two sides at a time, when there are more.
    private static func equations(_ line: [String]) -> [[String]] {
        var sides: [ArraySlice<String>] = [], depth = 0, start = line.startIndex
        for (place, sign) in line.enumerated() {
            if ["{", "(", "[", "\\{", "\\left"].contains(sign) || sign.hasPrefix("\\begin{") { depth += 1 }
            if ["}", ")", "]", "\\}", "\\right"].contains(sign) || sign.hasPrefix("\\end{") { depth -= 1 }
            guard sign == "=", depth == 0 else { continue }
            sides.append(line[start..<place])
            start = place + 1
        }
        sides.append(line[start...])
        guard sides.count > 2 else { return [] }
        return zip(sides, sides.dropFirst()).map { $0 + ["="] + $1 }
    }

    private static let silent: Set<String> = [
        "{", "}", "~", "\\left", "\\right", "\\middle", "\\big", "\\Big", "\\bigg", "\\Bigg", "\\bigl", "\\bigr", "\\Bigl", "\\Bigr", "\\biggl", "\\biggr",
        "\\Biggl", "\\Biggr", "\\bigm", "\\displaystyle", "\\textstyle", "\\scriptstyle", "\\limits", "\\nolimits", "\\,", "\\;", "\\:", "\\!", "\\ ", "\\>",
        "\\quad", "\\qquad", "\\mathrm", "\\operatorname", "\\mathbf", "\\text", "\\textrm", "\\textbf", "\\mbox", "\\mathit", "\\mathsf", "\\mathbb",
        "\\mathcal", "\\mathfrak", "\\mathscr", "\\boldsymbol", "\\bm", "\\rm", "\\bf", "\\it", "\\cal", "\\hline",
    ]

    private static let names: Set<String> = [
        "\\sin", "\\cos", "\\tan", "\\log", "\\ln", "\\lim", "\\inf", "\\sup", "\\max", "\\min", "\\exp", "\\det", "\\dim", "\\ker", "\\arg", "\\Pr",
        "\\deg", "\\gcd", "\\hom", "\\cot", "\\sec", "\\csc", "\\sinh", "\\cosh", "\\tanh", "\\arctan", "\\arcsin", "\\arccos", "\\liminf", "\\limsup",
    ]

    private static let same: [String: [String]] = {
        var table: [String: [String]] = [
            "\\ldots": [".", ".", "."], "\\dots": [".", ".", "."], "\\cdots": [".", ".", "."], "\\dotsc": [".", ".", "."], "\\coloneqq": [":", "="],
            "\\argmax": ["a", "r", "g", "m", "a", "x"], "\\argmin": ["a", "r", "g", "m", "i", "n"], "\\lbrace": ["\\{"], "\\rbrace": ["\\}"],
        ]
        for (name, others) in [
            ("'", ["\\prime"]), ("*", ["\\ast", "\\star"]), ("\\rightarrow", ["\\to", "\\longrightarrow"]), ("\\leftarrow", ["\\gets"]),
            ("\\Rightarrow", ["\\implies", "\\Longrightarrow"]), ("\\Leftrightarrow", ["\\iff"]), ("\\Vert", ["\\|", "\\lVert", "\\rVert"]),
            ("|", ["\\vert", "\\mid", "\\lvert", "\\rvert"]), ("\\leq", ["\\le", "\\leqslant"]), ("\\geq", ["\\ge", "\\geqslant"]), ("\\neq", ["\\ne"]),
            ("\\epsilon", ["\\varepsilon"]), ("\\phi", ["\\varphi"]), ("\\bar", ["\\overline"]), ("\\hat", ["\\widehat"]), ("\\tilde", ["\\widetilde"]),
            ("\\frac", ["\\dfrac", "\\tfrac"]), (":", ["\\colon"]), ("[", ["\\lbrack"]), ("]", ["\\rbrack"]),
        ] { for other in others { table[other] = [name] } }
        return table
    }()
}
