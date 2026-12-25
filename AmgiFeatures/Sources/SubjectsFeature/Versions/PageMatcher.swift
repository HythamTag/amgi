//
//  PageMatcher.swift
//  SubjectsFeature
//

import Foundation

/// Finds out which page of a new version belongs to which page of the old one.
enum PageMatcher {
    /// What a page says and how it looks, small.
    struct Page: Sendable {
        static let width = 64
        static let height = 48

        let words: [String]
        /// Grey, row by row.
        let picture: [UInt8]

        init(text: String, picture: [UInt8]) {
            words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            self.picture = picture
        }
    }

    struct Match: Hashable, Sendable {
        /// Counted from zero.
        let old: Int
        let new: Int
        /// Nothing but the page number can be different.
        let isSame: Bool
    }

    /// Under this two pages have nothing to do with each other.
    private static let related = 0.5

    /// In the order of the new pages. Pages that came or went are not in it.
    static func matches(old: [Page], new: [Page]) -> [Match] {
        guard !old.isEmpty, !new.isEmpty else { return [] }
        let likeness = old.map { one in new.map { Self.likeness(one, $0) } }
        // The pairs with the best sum that keep their order.
        var best = [[Double]](repeating: [Double](repeating: 0, count: new.count + 1), count: old.count + 1)
        for i in old.indices.reversed() {
            for j in new.indices.reversed() {
                let pair = likeness[i][j] >= related ? likeness[i][j] - related + best[i + 1][j + 1] : 0
                best[i][j] = max(best[i + 1][j], best[i][j + 1], pair)
            }
        }
        var pairs: [Int: Int] = [:], i = 0, j = 0
        while i < old.count, j < new.count {
            if best[i][j] == best[i + 1][j] {
                i += 1
            } else if best[i][j] == best[i][j + 1] {
                j += 1
            } else {
                pairs[j] = i
                i += 1
                j += 1
            }
        }
        // A page that stands somewhere else now, but is the same.
        for i in old.indices where !pairs.values.contains(i) {
            if let j = new.indices.first(where: { pairs[$0] == nil && likeness[i][$0] >= 1 }) { pairs[j] = i }
        }
        return pairs.sorted { $0.key < $1.key }.map { Match(old: $0.value, new: $0.key, isSame: likeness[$0.value][$0.key] >= 1) }
    }

    /// 1 and more for the same page.
    private static func likeness(_ old: Page, _ new: Page) -> Double {
        let words = sameWords(old.words, new.words), looks = looks(old.picture, new.picture)
        if words == 1 || min(old.words.count, new.words.count) < 3, looks.isSame { return 1 + 0.5 * words }
        // Few words say little, and an empty page nothing.
        let few = Double(min(old.words.count, new.words.count, 12)) / 12
        return min(0.75 * few * words + (1 - 0.75 * few) * looks.likeness, 0.99)
    }

    /// The part of the words that both have. Numbers alone can be the number
    /// of the page.
    private static func sameWords(_ old: [String], _ new: [String]) -> Double {
        let old = old.filter { !$0.allSatisfy(\.isNumber) }, new = new.filter { !$0.allSatisfy(\.isNumber) }
        guard !old.isEmpty || !new.isEmpty else { return 1 }
        if old == new { return 1 }
        var left = old.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }, both = 0
        for word in new where left[word, default: 0] > 0 {
            left[word, default: 0] -= 1
            both += 1
        }
        return min(2 * Double(both) / Double(old.count + new.count), 0.98)
    }

    private static func looks(_ old: [UInt8], _ new: [UInt8]) -> (likeness: Double, isSame: Bool) {
        let width = Page.width, height = Page.height
        guard old.count == width * height, new.count == old.count else { return (0, false) }
        // How much ink both have at the same place, on the paper of each.
        func ink(_ picture: [UInt8]) -> [Double] {
            let paper = Double(picture.sorted()[picture.count * 7 / 8])
            return picture.map { abs(paper - Double($0)) }
        }
        let first = ink(old), second = ink(new)
        var shared = 0.0, all = 0.0
        for index in first.indices {
            shared += min(first[index], second[index])
            all += max(first[index], second[index])
        }
        // The number of the page is at the bottom or at the top.
        var isSame = true
        let cell = 8
        for top in stride(from: 0, to: height, by: cell) where isSame {
            for left in stride(from: 0, to: width, by: cell) {
                var difference = 0
                for y in max(top, height / 16)..<min(top + cell, height - height / 12) {
                    for x in left..<left + cell { difference += abs(Int(old[y * width + x]) - Int(new[y * width + x])) }
                }
                if difference > cell * cell * 3 { isSame = false }
            }
        }
        return (all < 1 ? 1 : shared / all, isSame)
    }
}
