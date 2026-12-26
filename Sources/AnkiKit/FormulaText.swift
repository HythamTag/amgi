//
//  FormulaText.swift
//  AnkiKit
//

import Foundation

/// A formula in plain letters, "rₜ₊₁ + γ max Q(s′, a)", for places that show
/// a card on one line. It is there to recognise a card, not to learn from.
public enum FormulaText {
    public static func plain(_ tex: String) -> String {
        var reader = Reader(tex)
        return reader.sequence(until: nil).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private struct Reader {
    private let tex: [Character]
    private var at = 0

    init(_ tex: String) { self.tex = Array(tex) }

    private var next: Character? { at < tex.count ? tex[at] : nil }

    private mutating func skipSpace() {
        while let one = next, one.isWhitespace { at += 1 }
    }

    /// Everything up to `end`, which is read too.
    mutating func sequence(until end: Character?) -> String {
        var out = ""
        while let one = next {
            at += 1
            if one == end { return out }
            switch one {
            case "^": raise(&out)
            case "_": out += Self.script(argument(), Self.below, sign: "_")
            case "\\": command(&out)
            case "{": out += sequence(until: "}")
            case "}", "$": break
            case "~", "&": out += " "
            case "-": out += "−"
            case "'": out += "′"
            default: out.append(one)
            }
        }
        return out
    }

    /// One sign, one command, or a group.
    private mutating func argument() -> String {
        skipSpace()
        guard let one = next else { return "" }
        at += 1
        switch one {
        case "{": return sequence(until: "}")
        case "\\":
            var out = ""
            command(&out)
            return out
        case "-": return "−"
        default: return String(one)
        }
    }

    private mutating func raise(_ out: inout String) {
        let words = argument().trimmingCharacters(in: .whitespaces)
        // These stand high by themselves.
        out += words.allSatisfy { "′*∗ᵀ†".contains($0) } ? words : Self.script(words, Self.above, sign: "^")
    }

    private mutating func command(_ out: inout String) {
        guard let first = next else { return }
        guard first.isASCII, first.isLetter else {
            at += 1
            switch first {
            case "\\": out += "; "
            case "!": break
            case ",", ";", ":", " ": out += " "
            case "|": out += "‖"
            default: out.append(first)
            }
            return
        }
        var name = ""
        while let one = next, one.isASCII, one.isLetter {
            name.append(one)
            at += 1
        }
        switch name {
        case "frac", "tfrac", "dfrac", "cfrac":
            let top = argument()
            out += Self.grouped(top) + "/" + Self.grouped(argument())
        case "sqrt":
            skipSpace()
            if next == "[" {
                at += 1
                out += Self.script(sequence(until: "]"), Self.above, sign: "")
            }
            out += "√" + Self.grouped(argument())
        case "left", "right", "middle":
            skipSpace()
            // A point stands for no bracket at all.
            if next == "." { at += 1 }
        case "begin":
            let kind = argument()
            skipSpace()
            if kind == "array", next == "{" { _ = argument() }
            out += Self.isMatrix(kind) ? "[" : ""
        case "end":
            let kind = argument()
            while let last = out.last, last == ";" || last.isWhitespace { out.removeLast() }
            out += Self.isMatrix(kind) ? "]" : ""
        case "underbrace", "overbrace":
            out += argument()
            // Its words stand below or above.
            skipSpace()
            if next == "_" || next == "^" {
                at += 1
                _ = argument()
            }
        case "mathbb":
            out += argument().map { Self.hollow[$0] ?? String($0) }.joined()
        case "color", "label", "tag", "hspace", "vspace", "phantom":
            _ = argument()
        default:
            if let mark = Self.marks[name] {
                let words = argument()
                out += words.count == 1 ? words + mark : words
            } else if Self.wrappers.contains(name) {
                out += argument()
            } else if let sign = Self.signs[name] {
                out += sign
            } else if !Self.silent.contains(name) {
                // "log", "max", and all that is not known. It must not grow
                // together with the letters around it.
                if out.last?.isLetter == true || out.last == ")" { out += " " }
                out += name
                if let one = next, one.isLetter || one == "\\" { out += " " }
            }
        }
    }

    // MARK: Look

    private static func isMatrix(_ kind: String) -> Bool { kind.hasSuffix("matrix") || kind == "array" }

    /// In brackets when it is more than one thing.
    private static func grouped(_ words: String) -> String {
        let words = words.trimmingCharacters(in: .whitespaces)
        return words.contains { $0.isWhitespace || "+−=·×/".contains($0) } ? "(\(words))" : words
    }

    /// Small letters where there are such. If not, the sign says what it is.
    private static func script(_ words: String, _ small: [Character: Character], sign: String) -> String {
        let words = words.filter { !$0.isWhitespace }
        let letters = words.compactMap { small[$0] }
        if letters.count == words.count { return String(letters) }
        return sign + (words.count > 1 && !words.allSatisfy(\.isLetter) ? "(\(words))" : words)
    }

    private static func pairs(_ from: String, _ to: String) -> [Character: Character] {
        Dictionary(zip(from, to), uniquingKeysWith: { first, _ in first })
    }

    private static let above = pairs("0123456789+−=()abcdefghijklmnoprstuvwxyzTABDEGHIJKLMNOPRUVW", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻᵀᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵁⱽᵂ")
    private static let below = pairs("0123456789+−=()aehijklmnoprstuvxβγρφχ", "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓᵦᵧᵨᵩᵪ")

    private static let hollow: [Character: String] = [
        "E": "𝔼", "R": "ℝ", "N": "ℕ", "Z": "ℤ", "P": "ℙ", "Q": "ℚ", "C": "ℂ", "S": "𝕊", "V": "𝕍", "I": "𝕀", "1": "𝟙",
    ]
    private static let marks = [
        "hat": "\u{302}", "widehat": "\u{302}", "bar": "\u{304}", "overline": "\u{304}", "tilde": "\u{303}", "widetilde": "\u{303}",
        "dot": "\u{307}", "ddot": "\u{308}", "vec": "\u{20D7}", "underline": "\u{332}",
    ]
    private static let wrappers: Set<String> = [
        "text", "textbf", "textit", "textrm", "texttt", "textsf", "mathrm", "mathbf", "mathit", "mathsf", "mathtt", "mathcal", "mathscr",
        "mathfrak", "boldsymbol", "bm", "operatorname", "mbox", "boxed", "cancel", "substack", "mathop",
    ]
    private static let silent: Set<String> = [
        "displaystyle", "textstyle", "scriptstyle", "limits", "nolimits", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr",
        "biggl", "biggr", "Biggl", "Biggr", "bigm", "Bigm", "hline", "nonumber", "notag", "rm", "bf",
    ]
    private static let signs = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ", "eta": "η", "theta": "θ",
        "vartheta": "ϑ", "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ", "varrho": "ϱ",
        "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω", "Gamma": "Γ",
        "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "nabla": "∇", "partial": "∂", "infty": "∞", "ell": "ℓ", "hbar": "ℏ", "Re": "Re", "Im": "Im", "emptyset": "∅", "varnothing": "∅",
        "sum": "∑", "prod": "∏", "int": "∫", "iint": "∬", "oint": "∮", "bigcup": "⋃", "bigcap": "⋂", "cdot": "·", "times": "×", "pm": "±",
        "mp": "∓", "div": "÷", "ast": "∗", "star": "⋆", "circ": "∘", "bullet": "•", "oplus": "⊕", "ominus": "⊖", "otimes": "⊗", "odot": "⊙",
        "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠", "ll": "≪", "gg": "≫", "approx": "≈", "sim": "∼", "simeq": "≃",
        "cong": "≅", "equiv": "≡", "propto": "∝", "preceq": "⪯", "succeq": "⪰", "prec": "≺", "succ": "≻", "in": "∈", "notin": "∉", "ni": "∋",
        "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇", "cup": "∪", "cap": "∩", "setminus": "∖", "sqcap": "⊓", "sqcup": "⊔",
        "sqsubseteq": "⊑", "sqsupseteq": "⊒", "wedge": "∧", "land": "∧", "vee": "∨", "lor": "∨", "neg": "¬", "lnot": "¬", "forall": "∀",
        "exists": "∃", "vdash": "⊢", "models": "⊨", "top": "ᵀ", "intercal": "ᵀ", "bot": "⊥", "perp": "⊥", "parallel": "∥", "to": "→",
        "rightarrow": "→", "longrightarrow": "→", "leftarrow": "←", "gets": "←", "longleftarrow": "←", "uparrow": "↑", "downarrow": "↓",
        "leftrightarrow": "↔", "Rightarrow": "⇒", "Longrightarrow": "⇒", "implies": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔", "iff": "⇔",
        "mapsto": "↦", "mid": "|", "vert": "|", "lvert": "|", "rvert": "|", "Vert": "‖", "lVert": "‖", "rVert": "‖", "langle": "⟨",
        "rangle": "⟩", "lfloor": "⌊", "rfloor": "⌋", "lceil": "⌈", "rceil": "⌉", "lbrace": "{", "rbrace": "}", "prime": "′", "dagger": "†",
        "dots": "…", "ldots": "…", "cdots": "…", "vdots": "⋮", "ddots": "⋱", "quad": " ", "qquad": " ", "degree": "°", "angle": "∠",
        "triangle": "△", "square": "□", "checkmark": "✓",
    ]
}
