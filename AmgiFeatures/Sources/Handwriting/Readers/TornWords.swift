//
//  TornWords.swift
//  Handwriting
//

import CoreGraphics
import Foundation

/// Wide letters look like several words in a picture: "HE AL TH".
enum TornWords {
    /// Pieces are one word when they are close to each other, make a word
    /// together, and at least one of them is none. "in to" and "the n" stay.
    static func joined(_ words: [RowPart.Word], strokes: [CGRect], isWord: (String) -> Bool) -> [RowPart.Word] {
        guard words.count > 1, !strokes.isEmpty else { return words }
        let letter = InkLines.letterHeight(of: strokes)
        var all: [RowPart.Word] = [], start = 0
        while start < words.count {
            var end = start + 1
            for last in stride(from: min(start + most, words.count), to: start + 1, by: -1)
            where isOne(Array(words[start..<last]), strokes, letter: letter, isWord: isWord) {
                end = last
                break
            }
            let pieces = words[start..<end]
            all.append(pieces.count == 1 ? words[start] : RowPart.Word(
                text: pieces.map(\.text).joined(), rect: pieces.dropFirst().reduce(words[start].rect) { $0.union($1.rect) }
            ))
            start = end
        }
        return all
    }

    private static let most = 5

    private static func isOne(_ pieces: [RowPart.Word], _ strokes: [CGRect], letter: CGFloat, isWord: (String) -> Bool) -> Bool {
        // A comma ends a word, and can only follow the last piece.
        let texts = pieces.enumerated().map { $0 == pieces.count - 1 ? $1.text.trimmingCharacters(in: .punctuationCharacters) : $1.text }
        guard texts.allSatisfy({ $0.count > 1 && $0.allSatisfy(\.isLetter) }), !texts.allSatisfy({ isWord($0.lowercased()) }),
              isWord(texts.joined().lowercased()) else { return false }
        return zip(pieces, pieces.dropFirst()).allSatisfy { gap($0.rect, $1.rect, strokes) < letter * 0.5 }
    }

    /// The white between two pieces. The places of the reader are not exact, so
    /// the ink on both sides counts.
    private static func gap(_ left: CGRect, _ right: CGRect, _ strokes: [CGRect]) -> CGFloat {
        let cut = (left.maxX + right.minX) / 2
        let end = strokes.filter { $0.midX <= cut }.map(\.maxX).max(), start = strokes.filter { $0.midX > cut }.map(\.minX).min()
        guard let end, let start else { return .infinity }
        return start - end
    }
}
