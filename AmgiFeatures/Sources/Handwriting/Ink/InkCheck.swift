//
//  InkCheck.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// Compares what a reader found with the ink. A reader can be sure of every
/// sign it saw and still have missed one, such as the square in "x² + y".
package enum InkCheck {
    /// Something in the ink has no sign, or the other way round.
    package static func misses(_ signs: [ReadSign], in strokes: [InkStroke]) -> Bool {
        let parts = InkParts.split(strokes).map(\.bounds), letter = InkLines.letterHeight(of: strokes.map(\.bounds))
        let names = signs.map(\.text), marks = hanging(parts, letter: letter)
        if marks.high > count(of: "^", in: names) + names.count(where: highOnes.contains) { return true }
        if marks.low > count(of: "_", in: names) { return true }
        // How many pieces of ink the signs need, and how many they can have.
        let seen = signs.filter(\.isVisible)
        let large = parts.count { max($0.width, $0.height) > letter * 0.3 }
        return large > seen.reduce(2) { $0 + most($1.text) } + names.count(where: bars.contains) * 2 || strokes.count * 5 < seen.count * 2
    }

    // MARK: High and low

    /// Powers and indices: small pieces right behind a larger one, with
    /// nothing below or above them. Several in a row count once.
    static func hanging(_ parts: [CGRect], letter: CGFloat) -> (high: Int, low: Int) {
        var high = 0, low = 0, last: (isHigh: Bool, end: CGFloat)?
        let all = parts, parts = parts.filter { $0.height > letter * 0.3 }.sorted { $0.minX < $1.minX }
        for (number, part) in parts.enumerated() {
            guard let before = parts[..<number].filter({ $0.midX < part.minX && $0.height * 0.8 > part.height }).max(by: { $0.maxX < $1.maxX }),
                  part.minX - before.maxX < letter * 0.8 else { continue }
            let others = all.filter { $0 != part && $0 != before && $0.maxX > part.minX - letter * 0.2 && $0.minX < part.maxX + letter * 0.2 }
            let isHigh = part.maxY < before.midY + before.height * 0.05 && part.midY < before.minY + before.height * 0.25
            let isLow = part.minY > before.midY && part.maxY > before.maxY + before.height * 0.15
            guard isHigh && !others.contains(where: { $0.midY > part.maxY }) || isLow && !others.contains(where: { $0.midY < part.minY }) else { continue }
            // "x^{n+1}" is one power.
            if let last, last.isHigh == isHigh, part.minX - last.end < letter * 0.8 { continue }
            if isHigh { high += 1 } else { low += 1 }
            last = (isHigh, part.maxX)
        }
        return (high, low)
    }

    private static func count(of sign: String, in names: [String]) -> Int { names.count { $0 == sign } }

    /// They stand high without a "^".
    private static let highOnes: Set<String> = [
        "'", "\\prime", "\\sum", "\\prod", "\\int", "\\max", "\\min", "\\hat", "\\bar", "\\tilde", "\\vec", "\\dot", "\\overline", "\\frac", "\\dfrac", "\\sqrt",
        "\\star", "\\ast", "*", "\\circ", "\\dagger", "\\top", "\"", "`",
    ]
    private static let bars: Set<String> = ["\\frac", "\\dfrac", "\\tfrac", "\\sqrt", "\\overline", "\\underline", "\\hat", "\\bar", "\\tilde", "\\vec", "\\dot", "\\binom"]

    /// Pieces of ink that one sign can have, when someone lifts the pen.
    private static func most(_ sign: String) -> Int {
        if let many = several[sign] { return many }
        // "\log" and "\mathrm{exp}": one for each letter, and the dot of an i.
        if sign.hasPrefix("\\"), sign.count > 2, names.contains(sign) || sign.hasSuffix("}") { return sign.count + 1 }
        return 2
    }

    private static let several: [String: Int] = [
        "=": 2, "\\equiv": 3, "\\approx": 2, "\\neq": 3, "\\leq": 2, "\\geq": 2, "\\cdots": 3, "\\ldots": 3, "\\dots": 3, "\\div": 3, "\\sum": 3, "E": 4, "F": 3, "H": 3,
        "\\pi": 3, "\\Pi": 3, "-": 1, "(": 1, ")": 1, "1": 2, ",": 1, ".": 1, "\\cdot": 1, "|": 1, "l": 1, "c": 1, "o": 1, "0": 1, "s": 1, "/": 1, "\\infty": 2,
    ]
    private static let names: Set<String> = [
        "\\log", "\\ln", "\\exp", "\\sin", "\\cos", "\\tan", "\\max", "\\min", "\\lim", "\\arg", "\\sup", "\\inf", "\\det", "\\Pr", "\\tanh", "\\sinh", "\\cosh",
    ]
}
