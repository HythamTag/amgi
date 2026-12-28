//
//  TeXSigns.swift
//  Handwriting
//

import Foundation

/// Takes LaTeX apart into its signs and puts it together again.
package enum TeXSigns {
    /// `\frac{a}{b}` becomes `\frac`, `{`, `a`, `}`, `{`, `b`, `}`. The names of
    /// environments and letters like `\mathbb{E}` stay whole.
    package static func split(_ tex: String) -> [String] {
        var signs: [String] = [], rest = Substring(tex)
        while let first = rest.first {
            if first.isWhitespace {
                rest.removeFirst()
                continue
            }
            var sign = String(rest.removeFirst())
            if first == "\\", let next = rest.first {
                if next.isASCII, next.isLetter {
                    let name = rest.prefix { $0.isASCII && $0.isLetter }
                    sign += name
                    rest = rest.dropFirst(name.count)
                    if whole.contains(sign) { sign += group(&rest, isText: texts.contains(sign)) }
                } else {
                    sign.append(rest.removeFirst())
                }
            }
            signs.append(sign)
        }
        return signs
    }

    private static let whole: Set<String> = [
        "\\begin", "\\end", "\\mathbb", "\\mathcal", "\\mathfrak", "\\mathscr", "\\text", "\\operatorname", "\\mathrm", "\\textrm", "\\textbf", "\\mbox",
    ]

    /// Only in these a space is a space.
    private static let texts: Set<String> = ["\\text", "\\textrm", "\\textbf", "\\mbox"]

    /// `{array}` when it follows directly, or nothing.
    private static func group(_ rest: inout Substring, isText: Bool) -> String {
        let start = rest.drop { $0.isWhitespace }
        guard start.first == "{" else { return "" }
        var depth = 0
        for place in start.indices {
            if start[place] == "{" { depth += 1 }
            if start[place] == "}" { depth -= 1 }
            guard depth == 0 else { continue }
            let found = String(start[...place])
            rest = start[start.index(after: place)...]
            // The readers write "\mathrm { l o g }".
            let inside = String(found.dropFirst().dropLast())
            return "{" + (isText ? inside.trimmingCharacters(in: .whitespaces) : inside.filter { !$0.isWhitespace }) + "}"
        }
        return ""
    }

    /// The same for signs that a reader gave one by one: `\mathbb`, `{`, `E`, `}`
    /// are one sign.
    static func grouped(_ signs: [ReadSign]) -> [ReadSign] {
        var out: [ReadSign] = [], place = 0
        while place < signs.count {
            var sign = signs[place]
            place += 1
            guard whole.contains(sign.text), place < signs.count, signs[place].text == "{" else {
                out.append(sign)
                continue
            }
            var depth = 0, end = place
            repeat {
                if signs[end].text == "{" { depth += 1 }
                if signs[end].text == "}" { depth -= 1 }
                end += 1
            } while depth > 0 && end < signs.count
            let inside = signs[(place + 1)..<max(end - (depth == 0 ? 1 : 0), place + 1)]
            let name = sign.text, letters = inside.map(\.text).joined()
            sign.sureness = min(sign.sureness, inside.map(\.sureness).min() ?? 1)
            sign.text = name + "{" + letters + "}"
            if inside.count == 1, let one = inside.first { sign.others = one.others.map { name + "{" + $0 + "}" } + [letters] }
            out.append(sign)
            place = end
        }
        return out
    }

    /// The signs of a text that a reader gave in pieces like `)^{\`. A sign is as
    /// sure as the least sure of its pieces.
    static func signs(of pieces: [ReadSign]) -> [ReadSign] {
        var letters: [Character] = [], owner: [Int] = [], places: [Range<Int>] = []
        for (number, piece) in pieces.enumerated() {
            let own = piece.text.filter { !$0.isWhitespace }
            places.append(letters.count..<(letters.count + own.count))
            letters += own
            owner += own.map { _ in number }
        }
        var out: [ReadSign] = [], start = 0
        for sign in split(pieces.map(\.text).joined()) {
            let area = start..<min(start + sign.count { !$0.isWhitespace }, letters.count)
            start = area.upperBound
            // Around the whole formula.
            if ["\\[", "\\]", "\\(", "\\)", "$"].contains(sign) { continue }
            var new = ReadSign(sign)
            for number in Set(owner[area]).sorted() {
                new.sureness = min(new.sureness, pieces[number].sureness)
                let place = places[number], inside = place.clamped(to: area)
                for other in pieces[number].others {
                    // Another piece says something about this sign only when the
                    // rest of it is the same.
                    let other = Array(other.filter { !$0.isWhitespace })
                    let front = letters[place.lowerBound..<inside.lowerBound], back = letters[inside.upperBound..<place.upperBound]
                    guard other.count > front.count + back.count, other.starts(with: front), other.reversed().starts(with: back.reversed()) else { continue }
                    let middle = other.dropFirst(front.count).dropLast(back.count)
                    let text = String(letters[area.lowerBound..<inside.lowerBound] + middle + letters[inside.upperBound..<area.upperBound])
                    if text != sign, !new.others.contains(text), isOne(text) { new.others.append(text) }
                }
            }
            out.append(new)
        }
        return out
    }

    /// A single sign that LaTeX knows and that can be seen.
    private static func isOne(_ text: String) -> Bool {
        split(text) == [text] && text != "\\" && isVisible(text) && (text.count == 1 || text.hasSuffix("}") || Lookalikes.all.contains(text))
    }

    /// With a space only where LaTeX needs one.
    package static func joined(_ signs: [String]) -> String {
        var tex = ""
        for sign in signs {
            if needsSpace(tex, before: sign) { tex += " " }
            tex += sign
        }
        return tex
    }

    private static func needsSpace(_ tex: String, before sign: String) -> Bool {
        guard let next = sign.first, next.isASCII, next.isLetter else { return false }
        let name = tex.reversed().prefix { $0.isASCII && $0.isLetter }
        guard !name.isEmpty else { return false }
        return tex.dropLast(name.count).last == "\\"
    }

    /// Whether all signs of a formula are also in the other one, in the same
    /// order: "x+y" is in "x^2+y^2".
    package static func isPart(_ tex: String, of other: String) -> Bool {
        var rest = FormulaShape.of(split(other)).map(\.text)[...]
        return FormulaShape.of(split(tex)).allSatisfy { sign in
            guard let place = rest.firstIndex(of: sign.text) else { return false }
            rest = rest[(place + 1)...]
            return true
        }
    }

    /// Something to see, not only an order for the signs around it.
    package static func isVisible(_ sign: String) -> Bool { !layout.contains(sign) && !sign.hasPrefix("\\begin") && !sign.hasPrefix("\\end") }

    private static let layout: Set<String> = [
        "{", "}", "^", "_", "&", "~", "\\\\", "\\frac", "\\dfrac", "\\tfrac", "\\sqrt", "\\left", "\\right", "\\big", "\\Big", "\\bigg", "\\Bigg", "\\bigl",
        "\\bigr", "\\Bigl", "\\Bigr", "\\,", "\\;", "\\:", "\\!", "\\ ", "\\quad", "\\qquad", "\\displaystyle", "\\textstyle", "\\scriptstyle", "\\limits",
        "\\nolimits", "\\mathrm", "\\mathbf", "\\mathit", "\\mathsf", "\\mathbb", "\\mathcal", "\\mathfrak", "\\mathscr", "\\boldsymbol", "\\bm", "\\text",
        "\\operatorname", "\\overline", "\\underline", "\\overset", "\\underset", "\\stackrel", "\\binom", "\\underbrace", "\\overbrace", "\\hat", "\\bar",
        "\\tilde", "\\vec", "\\dot", "\\ddot", "\\widehat", "\\widetilde", "\\substack", "\\pmod", "\\hline", "\\middle", "\\not", "\\phantom", "\\mathop",
    ]

    // MARK: Repairs

    /// A reader can lose a brace or stop in the middle. This closes what is
    /// open, and drops what closes nothing, so that the rest can be drawn.
    static func repaired(_ signs: [ReadSign]) -> [ReadSign] {
        var out: [ReadSign] = [], open: [String] = []
        for sign in signs {
            switch sign.text {
            case "{": open.append("}")
            case "\\left": open.append("\\right")
            case let begin where begin.hasPrefix("\\begin{"): open.append("\\end{" + begin.dropFirst(7))
            case "}", "\\right":
                guard let place = open.lastIndex(of: sign.text) else { continue }
                close(&open, to: place, &out)
                open.removeLast()
            case let end where end.hasPrefix("\\end{"):
                guard let place = open.lastIndex(of: end) else { continue }
                close(&open, to: place, &out)
                open.removeLast()
            default: break
            }
            out.append(sign)
        }
        close(&open, to: -1, &out)
        return withoutEmptyEnds(out)
    }

    private static func close(_ open: inout [String], to place: Int, _ out: inout [ReadSign]) {
        while open.count - 1 > place, let end = open.popLast() {
            out.append(ReadSign(end))
            if end == "\\right" { out.append(ReadSign(".")) }
        }
    }

    /// `x^` alone is an error in LaTeX.
    private static func withoutEmptyEnds(_ signs: [ReadSign]) -> [ReadSign] {
        var out: [ReadSign] = []
        for (number, sign) in signs.enumerated() {
            let next = signs.dropFirst(number + 1).first?.text
            let wantsMore = ["^", "_"].contains(sign.text)
            if wantsMore, next.map({ ["}", "^", "_", "&", "\\\\", "\\right"].contains($0) || $0.hasPrefix("\\end") }) ?? true { continue }
            out.append(sign)
        }
        return out
    }
}
