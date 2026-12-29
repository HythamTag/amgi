//
//  PrintedText.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import PDFKit

/// The words of a slide as one text. PDFKit leaves out the break between two
/// lines, so the last word of one and the first of the next become one word.
enum PrintedText {
    /// What stands before the points of a list.
    private static let signs: Set<Character> = ["▶", "►", "▸", "▹", "▷", "‣", "•", "●", "◦", "▪", "■", "◾", "➢", "➤"]

    /// - Parameters:
    ///   - whole: the text as PDFKit gives it.
    ///   - lines: the same text line by line, and where each one lies.
    static func joined(_ whole: String, lines: [(text: String, rect: CGRect)]) -> String {
        func count(_ text: String) -> Int { text.reduce(0) { $1.isWhitespace ? $0 : $0 + 1 } }
        var breaks: Set<Int> = [], signs = 0, last: CGRect?
        for line in lines {
            // A raised or lowered sign is a line of its own for PDFKit.
            if let last, min(last.maxY, line.rect.maxY) - max(last.minY, line.rect.minY) < min(last.height, line.rect.height) * 0.3 { breaks.insert(signs) }
            signs += count(line.text)
            last = line.rect
        }
        // Other signs than in the whole text: then nobody knows where they go.
        if signs != count(whole) { breaks = [] }
        var rows = [""], number = 0
        for sign in whole {
            if sign.isNewline {
                rows.append("")
            } else if sign.isWhitespace {
                rows[rows.count - 1].append(" ")
            } else {
                if breaks.contains(number) { rows.append("") }
                rows[rows.count - 1].append(sign)
                number += 1
            }
        }
        return rows.map(withoutSign).flatMap { $0.split(separator: " ") }.joined(separator: " ")
    }

    private static func withoutSign(_ row: String) -> String {
        let row = row.trimmingCharacters(in: .whitespaces)
        guard let first = row.first, signs.contains(first) else { return row }
        return String(row.dropFirst())
    }
}

extension PDFSelection {
    /// All on one line, without the signs of a list.
    func words(on page: PDFPage) -> String {
        PrintedText.joined(string ?? "", lines: selectionsByLine().map { ($0.string ?? "", $0.bounds(for: page)) })
    }
}
