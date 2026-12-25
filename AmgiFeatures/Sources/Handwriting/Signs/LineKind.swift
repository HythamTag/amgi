//
//  LineKind.swift
//  Handwriting
//

import Foundation

/// Whether someone wrote words or a formula.
package enum LineKind: String, Codable, Sendable {
    case words, formula

    /// `text` is the line read as words. A formula read that way gives signs
    /// and pieces of letters, but no words.
    static func guess(_ text: String, isWord: (String) -> Bool) -> LineKind {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let length = parts.reduce(0) { $0 + $1.count }
        guard length > 0 else { return .formula }
        var inWords = 0, long = 0
        for part in parts {
            let word = part.trimmingCharacters(in: .punctuationCharacters)
            guard word.count > 1 || ["a", "i"].contains(word.lowercased()), word.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" }) else { continue }
            guard !functions.contains(word.lowercased()), isWord(word) else { continue }
            inWords += part.count
            if word.count > 2 { long += 1 }
        }
        let share = Double(inWords) / Double(length)
        let signs = text.count { mathSigns.contains($0) }
        // "where V = 0 at the goal" is words with a sign or two.
        if long >= 3, share >= 0.55 { return .words }
        return long >= 1 && share >= 0.6 && signs == 0 ? .words : .formula
    }

    private static let mathSigns: Set<Character> = [
        "=", "+", "∑", "∫", "√", "≤", "≥", "<", ">", "∈", "∇", "∂", "^", "_", "{", "}", "|", "±", "×", "÷", "→", "∞", "≈", "≠", "*", "/", "~",
    ]
    private static let functions: Set<String> = [
        "sin", "cos", "tan", "log", "ln", "exp", "lim", "max", "min", "arg", "det", "sup", "inf", "var", "cov", "tr", "diag", "sinh", "cosh", "mod",
    ]
}
