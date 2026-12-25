//
//  WrittenText.swift
//  Handwriting
//

package import CoreGraphics
import Foundation

/// A line of text that was put together from one or more rows on the paper.
package struct WrittenLine: Equatable, Sendable {
    package enum Piece: Equatable, Sendable { case words(String), formula(String) }

    /// Never `.goesOn`: that became a part of the line before.
    package var start: Paragraphs.Start
    package var pieces: [Piece]
    /// Which of the lines that were read are in it.
    package var lines: [Int]
    /// Something in it could not be read, or is not sure enough.
    package var isUnsure = false

    /// Nothing else is in it.
    package var formula: String? {
        guard start == .line, pieces.count == 1, case .formula(let tex) = pieces[0] else { return nil }
        return tex
    }
}

package enum WrittenText {
    /// What stands in a row belongs together, and so do the rows of a
    /// paragraph.
    /// - Parameter room: from where to where someone could write.
    package static func lines(
        of read: [ReadLine], room: ClosedRange<CGFloat>? = nil, isWord: (String) -> Bool = { _ in false }
    ) -> [WrittenLine] {
        var rows: [[Int]] = []
        for (number, line) in read.enumerated() {
            if line.isBeside, !rows.isEmpty { rows[rows.count - 1].append(number) } else { rows.append([number]) }
        }
        let unsure = rows.map { row in row.contains { read[$0].isUnsure } }
        let beginnings = Paragraphs.beginnings(of: zip(rows, unsure).map { row, isUnsure in
            Paragraphs.Row(text: isUnsure ? nil : text(of: row.map { read[$0] }), strokes: row.flatMap { read[$0].strokes.map(\.bounds) })
        }, room: room)
        let hasBullets = beginnings.contains { $0.start == .bullet }

        var all: [WrittenLine] = []
        for (number, row) in rows.enumerated() {
            var line = WrittenLine(start: beginnings[number].start, pieces: row.map { piece(read[$0]) }, lines: row, isUnsure: unsure[number])
            if case .words(let words)? = line.pieces.first { line.pieces[0] = .words(String(words.dropFirst(beginnings[number].sign))) }
            // In a list the dash before a formula is no minus.
            if hasBullets, line.formula != nil, !line.isUnsure, let first = read[row[0]].signs.first, ["-", "\\cdot", "\\bullet"].contains(first.text) {
                line.start = .bullet
                line.pieces = [.formula(Array(read[row[0]].signs.dropFirst()).tex)]
            }
            if line.start == .goesOn, var last = all.last, !last.isUnsure {
                last.pieces = joined(last.pieces, line.pieces, isWord: isWord)
                last.lines += line.lines
                all[all.count - 1] = last
            } else {
                if line.start == .goesOn { line.start = .line }
                all.append(line)
            }
        }
        return all
    }

    /// With a space between them, and without the dash of a word that had no
    /// more room.
    package static func joined(_ first: [WrittenLine.Piece], _ second: [WrittenLine.Piece], isWord: (String) -> Bool) -> [WrittenLine.Piece] {
        guard case .words(let before)? = first.last, case .words(let after)? = second.first else { return first + second }
        var words = before + " " + after
        if before.hasSuffix("-"), after.first?.isLowercase == true {
            let start = before.dropLast().split(separator: " ").last ?? "", end = after.prefix { $0.isLetter }
            words = String(before.dropLast()) + (isWord(String(start) + String(end)) ? "" : "-") + after
        }
        return first.dropLast() + [.words(words)] + second.dropFirst()
    }

    private static func piece(_ line: ReadLine) -> WrittenLine.Piece { line.kind == .words ? .words(line.words) : .formula(line.signs.tex) }

    /// `nil` for a row with nothing but a formula.
    private static func text(of row: [ReadLine]) -> String? {
        guard row.contains(where: { $0.kind == .words }) else { return nil }
        // A formula says nothing about capital and small letters.
        return row.map { $0.kind == .words ? $0.words : String(repeating: "□", count: max($0.signs.count(where: \.isVisible), 1)) }.joined(separator: " ")
    }
}

package extension ReadLine {
    /// Not sure enough to take the place of the handwriting unseen.
    var isUnsure: Bool { isEmpty || (kind == .formula && signs.contains(where: \.isUnsure)) }

    /// On one line of plain text: "V(s)", but not a fraction.
    var plain: String? {
        guard kind == .formula else { return words }
        let isFlat = !signs.isEmpty && signs.allSatisfy { $0.isVisible || Self.flat.contains($0.text) }
        guard isFlat else { return nil }
        return signs.filter(\.isVisible).map { TeXSigns.shown($0.text) }.joined()
    }

    /// Without them it reads the same.
    private static let flat: Set<String> = [
        "{", "}", "~", "\\left", "\\right", "\\,", "\\;", "\\:", "\\!", "\\ ", "\\quad", "\\qquad", "\\mathrm", "\\text", "\\operatorname",
    ]
}
