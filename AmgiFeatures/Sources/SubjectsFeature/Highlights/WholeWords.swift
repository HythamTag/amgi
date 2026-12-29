//
//  WholeWords.swift
//  SubjectsFeature
//

import CoreGraphics
import PDFKit

/// Nobody draws a loop exactly around words. What it cuts through is taken
/// whole when most of it is inside, and left out when most of it is not.
struct WholeWords {
    /// One printed sign after the other, a space as `nil`.
    let signs: [CGRect?]

    /// So much a word may add on a side. A long formula without a space stays
    /// as it was looped.
    static let most: CGFloat = 90

    /// - Parameter trims: leaves out rows that are hardly in the loop. Not when
    ///   somebody's own writing could lie there.
    func area(for loop: CGRect, trims: Bool) -> CGRect {
        let meant = signs.compactMap(\.self).filter { loop.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        guard !meant.isEmpty else { return loop }
        var area = meant.reduce(loop) { $0.union($1) }
        for word in words where Self.isMost(of: word, in: loop) {
            let new = area.union(word)
            if new.width - area.width <= Self.most, new.height - area.height <= Self.most / 2 { area = new }
        }
        guard trims else { return area }
        let text = meant.reduce(CGRect.null) { $0.union($1) }
        // Only whole rows above and below, so nothing beside them is lost.
        for sign in signs.compactMap(\.self) where sign.intersects(area) && !area.contains(sign) {
            if sign.midY > text.maxY { area.size.height = min(area.maxY, max(sign.minY, text.maxY)) - area.minY }
            if sign.midY < text.minY {
                let top = max(area.minY, min(sign.maxY, text.minY))
                area = CGRect(x: area.minX, y: top, width: area.width, height: area.maxY - top)
            }
        }
        return area
    }

    /// Signs side by side without a space.
    private var words: [CGRect] {
        var words: [CGRect] = [], last: CGRect?
        for sign in signs {
            guard let sign else {
                last = nil
                continue
            }
            // The end of a row has no space.
            if let before = last, let word = words.last, sign.minX >= before.minX, sign.minX - before.maxX < max(before.height, sign.height) / 2 {
                words[words.count - 1] = word.union(sign)
            } else {
                words.append(sign)
            }
            last = sign
        }
        return words
    }

    private static func isMost(of word: CGRect, in loop: CGRect) -> Bool {
        let part = word.intersection(loop), whole = word.width * word.height
        return !part.isNull && whole > 0 && part.width * part.height > whole / 2
    }
}

extension WholeWords {
    init(_ page: PDFPage) {
        let text = (page.string ?? "") as NSString
        signs = (0..<min(page.numberOfCharacters, text.length)).map { place in
            guard let letter = Unicode.Scalar(text.character(at: place)), letter.properties.isWhitespace else {
                return page.paperRect(page.characterBounds(at: place)).flatMap { $0.width > 0.5 && $0.height > 0.5 ? $0 : nil }
            }
            return nil
        }
    }
}
