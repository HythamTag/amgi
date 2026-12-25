//
//  PageWords.swift
//  SubjectsFeature
//

import Foundation

/// The words of every page of a document, to find the page that a card is
/// about. Rare words count more than those on every page, as in a search
/// engine (BM25).
struct PageWords: Sendable {
    struct Hit: Equatable, Sendable {
        /// Counted from zero.
        var page: Int
        var score: Double
    }

    private struct Page: Sendable {
        var counts: [String: Int]
        var length: Double
        /// The title: what stands there is what the page is about.
        var head: Set<String>
    }

    private let pages: [Page]
    /// On how many pages a word is.
    private let spread: [String: Int]
    private let usualLength: Double

    init(pages texts: [String]) {
        pages = texts.map { text in
            // The labels of a drawing can be thousands of numbers.
            let words = Self.words(text).prefix(400)
            return Page(
                counts: words.reduce(into: [:]) { $0[$1, default: 0] += 1 }, length: Double(words.count), head: Set(words.prefix(8))
            )
        }
        spread = pages.reduce(into: [:]) { all, page in
            for word in page.counts.keys { all[word, default: 0] += 1 }
        }
        usualLength = max(pages.map(\.length).reduce(0, +) / Double(max(pages.count, 1)), 1)
    }

    /// The best pages for a card. The words of the question count twice.
    func best(question: String, answer: String, count: Int = 3) -> [Hit] {
        let asked = Self.words(question)
        let wanted = (asked + asked + Self.words(answer)).reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let total = Double(pages.count)
        let weights = wanted.compactMap { word, times -> (word: String, weight: Double)? in
            guard let on = spread[word].map(Double.init) else { return nil }
            return (word, Double(min(times, 2)) * log(1 + (total - on + 0.5) / (on + 0.5)))
        }
        return pages.enumerated()
            .map { number, page in
                let evenness = 1.2 * (0.6 + 0.4 * page.length / usualLength)
                let score = weights.reduce(0.0) { sum, one in
                    guard let found = page.counts[one.word].map(Double.init) else { return sum }
                    return sum + one.weight * found * 2.2 / (found + evenness) * (page.head.contains(one.word) ? 1.5 : 1)
                }
                return Hit(page: number, score: score)
            }
            .filter { $0.score > 0 }
            .sorted { ($0.score, $1.page) > ($1.score, $0.page) }
            .prefix(count)
            .map(\.self)
    }

    // MARK: Words

    /// The words that mean something, all in their simple form.
    static func words(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        func end() {
            defer { word = "" }
            guard word.count > 2, !common.contains(word) else { return }
            words.append(simple(word))
        }
        for sign in text.lowercased() {
            if let greek = greek[sign] {
                end()
                word = greek
                end()
            } else if sign.isLetter || sign.isNumber {
                if let last = word.last, last.isNumber != sign.isNumber { end() }
                word.append(sign)
            } else {
                end()
            }
        }
        end()
        return words
    }

    /// "Policies" and "policy" are the same word.
    private static func simple(_ word: String) -> String {
        if word.count > 4, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        if word.count > 5, ["ses", "xes", "zes"].contains(where: word.hasSuffix) { return String(word.dropLast(2)) }
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    /// Cards have `\theta` where slides have θ.
    private static let greek: [Character: String] = [
        "α": "alpha", "β": "beta", "γ": "gamma", "δ": "delta", "ε": "epsilon", "ϵ": "epsilon", "θ": "theta", "λ": "lambda",
        "μ": "mu", "π": "pi", "ρ": "rho", "σ": "sigma", "τ": "tau", "φ": "phi", "ϕ": "phi", "ψ": "psi", "ω": "omega", "∇": "nabla",
        "∑": "sum", "∫": "int",
    ]

    private static let common: Set<String> = Set("""
        the and are for with from that this its can not then than which what why how when does have has was were will into only also \
        more most one two each every all any between because such there their they use used using give given name explain write show find \
        calculate source kit lecture pdf page pages slide slides exam points point part own question answer follows official solution \
        chance likely possible very expected your you standard derivation left right frac mathbf mathrm mathbb mathcal text begin end \
        aligned quad qquad cdot der die das und ist ein eine von mit für auf den dem des nicht oder auch wird sind
        """.split(separator: " ").map(String.init))
}
