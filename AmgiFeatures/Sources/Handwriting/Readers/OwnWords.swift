//
//  OwnWords.swift
//  Handwriting
//

import Foundation

/// Two readers look at the same words. The one for the lines of the pencil is
/// better, but only the one for pictures can be told the words of the cards,
/// such as “Jacobian”. So such a word counts when the picture shows it and the
/// lines nearly say it.
enum OwnWords {
    /// - Parameters:
    ///   - text: what the lines of the pencil say
    ///   - seen: what the picture says
    ///   - names: words of the cards that no dictionary has
    static func agreed(_ text: String, seen: String, names: [String]) -> String {
        let shown = Set(seen.split(whereSeparator: \.isWhitespace).map { core(String($0)).lowercased() })
        let known = names.filter { shown.contains($0.lowercased()) }
        guard !known.isEmpty else { return text }
        let own = Set(names.map { $0.lowercased() })
        return text.split(separator: " ", omittingEmptySubsequences: false).map { part in
            let word = String(part), middle = core(word)
            guard middle.count >= 4, !own.contains(middle.lowercased()), let range = word.range(of: middle) else { return word }
            let most = middle.count >= 6 ? 2 : 1
            let near = known.filter { name in
                // “Jacobians” is right as it is.
                !middle.lowercased().hasPrefix(name.lowercased()) && distance(name.lowercased(), middle.lowercased(), most: most) <= most
            }
            guard near.count == 1 else { return word }
            // A sentence can begin with it.
            let new = middle.first?.isUppercase == true ? near[0].prefix(1).uppercased() + near[0].dropFirst() : near[0]
            return word.replacingCharacters(in: range, with: new)
        }.joined(separator: " ")
    }

    /// Without the full stop or the brackets around it.
    private static func core(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters)
    }

    /// How many letters are wrong, missing or too many.
    static func distance(_ one: String, _ other: String, most: Int) -> Int {
        let a = Array(one), b = Array(other)
        guard (a.count - b.count).magnitude <= most else { return most + 1 }
        var row = Array(0...b.count)
        for i in a.indices {
            var before = row[0]
            row[0] = i + 1
            for j in b.indices {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, before + (a[i] == b[j] ? 0 : 1))
                before = above
            }
        }
        return row[b.count]
    }
}
