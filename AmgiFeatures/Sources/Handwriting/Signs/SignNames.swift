//
//  SignNames.swift
//  Handwriting
//

import Foundation

package extension TeXSigns {
    /// A sign as someone would write it: "ρ" for `\rho`.
    static func shown(_ sign: String) -> String {
        if let name = names[sign] { return name }
        for (start, base) in alphabets where sign.hasPrefix(start + "{") && sign.count == start.count + 3 {
            let letter = sign[sign.index(sign.endIndex, offsetBy: -2)]
            guard let value = letter.unicodeScalars.first?.value, letter.isASCII, letter.isLetter else { break }
            if let other = irregular[sign] { return other }
            let place = letter.isUppercase ? value - 65 : value - 97 + 26
            return Unicode.Scalar(base + place).map { String(Character($0)) } ?? String(letter)
        }
        // "\log" and "\operatorname{argmax}" are words.
        if sign.hasPrefix("\\"), let open = sign.firstIndex(of: "{") { return String(sign[sign.index(after: open)...].dropLast()) }
        return sign.count > 1 && sign.hasPrefix("\\") ? String(sign.dropFirst()) : sign
    }

    private static let alphabets: [(String, UInt32)] = [("\\mathbb", 0x1D538), ("\\mathcal", 0x1D49C), ("\\mathfrak", 0x1D504), ("\\mathbf", 0x1D400)]

    /// Those that Unicode knew earlier have another place there.
    private static let irregular: [String: String] = [
        "\\mathbb{C}": "ℂ", "\\mathbb{H}": "ℍ", "\\mathbb{N}": "ℕ", "\\mathbb{P}": "ℙ", "\\mathbb{Q}": "ℚ", "\\mathbb{R}": "ℝ", "\\mathbb{Z}": "ℤ",
        "\\mathcal{B}": "ℬ", "\\mathcal{E}": "ℰ", "\\mathcal{F}": "ℱ", "\\mathcal{H}": "ℋ", "\\mathcal{I}": "ℐ", "\\mathcal{L}": "ℒ", "\\mathcal{M}": "ℳ",
        "\\mathcal{R}": "ℛ", "\\mathfrak{C}": "ℭ", "\\mathfrak{H}": "ℌ", "\\mathfrak{I}": "ℑ", "\\mathfrak{R}": "ℜ", "\\mathfrak{Z}": "ℨ",
    ]

    private static let names: [String: String] = [
        "\\alpha": "α", "\\beta": "β", "\\gamma": "γ", "\\delta": "δ", "\\epsilon": "ϵ", "\\varepsilon": "ε", "\\zeta": "ζ", "\\eta": "η", "\\theta": "θ",
        "\\vartheta": "ϑ", "\\iota": "ι", "\\kappa": "κ", "\\lambda": "λ", "\\mu": "μ", "\\nu": "ν", "\\xi": "ξ", "\\pi": "π", "\\varpi": "ϖ", "\\rho": "ρ",
        "\\varrho": "ϱ", "\\sigma": "σ", "\\varsigma": "ς", "\\tau": "τ", "\\upsilon": "υ", "\\phi": "ϕ", "\\varphi": "φ", "\\chi": "χ", "\\psi": "ψ",
        "\\omega": "ω", "\\Gamma": "Γ", "\\Delta": "Δ", "\\Theta": "Θ", "\\Lambda": "Λ", "\\Xi": "Ξ", "\\Pi": "Π", "\\Sigma": "Σ", "\\Upsilon": "Υ",
        "\\Phi": "Φ", "\\Psi": "Ψ", "\\Omega": "Ω", "\\nabla": "∇", "\\partial": "∂", "\\infty": "∞", "\\sum": "∑", "\\prod": "∏", "\\int": "∫",
        "\\smallint": "∫", "\\oint": "∮", "\\iint": "∬", "\\times": "×", "\\cdot": "·", "\\div": "÷", "\\pm": "±", "\\mp": "∓", "\\leq": "≤", "\\le": "≤",
        "\\geq": "≥", "\\ge": "≥", "\\neq": "≠", "\\ne": "≠", "\\approx": "≈", "\\equiv": "≡", "\\sim": "∼", "\\simeq": "≃", "\\cong": "≅", "\\propto": "∝",
        "\\in": "∈", "\\notin": "∉", "\\ni": "∋", "\\subset": "⊂", "\\supset": "⊃", "\\subseteq": "⊆", "\\supseteq": "⊇", "\\cup": "∪", "\\cap": "∩",
        "\\emptyset": "∅", "\\varnothing": "∅", "\\forall": "∀", "\\exists": "∃", "\\neg": "¬", "\\wedge": "∧", "\\vee": "∨", "\\rightarrow": "→", "\\to": "→",
        "\\leftarrow": "←", "\\leftrightarrow": "↔", "\\Rightarrow": "⇒", "\\Leftarrow": "⇐", "\\Leftrightarrow": "⇔", "\\mapsto": "↦", "\\uparrow": "↑",
        "\\downarrow": "↓", "\\ldots": "…", "\\dots": "…", "\\cdots": "⋯", "\\vdots": "⋮", "\\ddots": "⋱", "\\prime": "′", "\\circ": "∘", "\\bullet": "•",
        "\\star": "⋆", "\\ast": "∗", "\\dagger": "†", "\\ell": "ℓ", "\\hbar": "ℏ", "\\Re": "ℜ", "\\Im": "ℑ", "\\aleph": "ℵ", "\\angle": "∠", "\\triangle": "△",
        "\\triangledown": "▽", "\\perp": "⊥", "\\parallel": "∥", "\\mid": "∣", "\\|": "‖", "\\{": "{", "\\}": "}", "\\langle": "⟨", "\\rangle": "⟩",
        "\\lceil": "⌈", "\\rceil": "⌉", "\\lfloor": "⌊", "\\rfloor": "⌋", "\\oplus": "⊕", "\\otimes": "⊗", "\\odot": "⊙", "\\ll": "≪", "\\gg": "≫", "\\ss": "ß",
        "\\%": "%", "\\_": "_", "\\&": "&", "\\#": "#", "\\$": "$", "\\setminus": "∖", "\\square": "□", "\\Box": "□", "\\therefore": "∴", "\\because": "∵",
    ]
}
