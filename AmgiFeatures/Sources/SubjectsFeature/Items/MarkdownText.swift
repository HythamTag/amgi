//
//  MarkdownText.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import UIKit

/// Markdown from another app, as typed words on a page.
@MainActor
enum MarkdownText {
    private enum ColumnAlign { case left, center, right }

    static func normalized(_ source: String) -> String {
        source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// The answer parser, with its paragraph breaks kept.
    static func parse(_ source: String) -> AnswerText {
        AnswerText(normalized(source), keepsEmptyLines: true)
    }

    /// Whether the words have any Markdown to show. Plain text stays as it was
    /// typed, with its empty lines.
    static func isRich(_ source: String) -> Bool { isRich(parse(source)) }

    static func isRich(_ answer: AnswerText) -> Bool {
        if hasTable(answer) { return true }
        return answer.lines.contains { line in
            if line.start != .line { return true }
            return line.pieces.contains { piece in
                switch piece {
                case .words: return false
                case .styled, .formula, .link: return true
                }
            }
        }
    }

    static func hasFormula(_ answer: AnswerText) -> Bool {
        let lines = answer.lines
        var index = 0
        while index < lines.count {
            if let end = tableEnd(at: index, in: lines) {
                index = end
                continue
            }
            if lines[index].pieces.contains(where: { if case .formula = $0 { return true }; return false }) { return true }
            index += 1
        }
        return false
    }

    static func typed(_ source: String, pictures: FormulaPage?, folder: WritingFolder?) async -> TypedText {
        let answer = parse(source)
        guard isRich(answer) else { return TypedText(plain: normalized(source)) }
        return await typed(answer, pictures: pictures, folder: folder)
    }

    static func typed(_ answer: AnswerText, pictures: FormulaPage?, folder: WritingFolder?) async -> TypedText {
        var text = TypedText()
        /// The same formula is drawn once and its PDF is saved once, however
        /// often it repeats in a long Markdown paste.
        var drawn: [String: (picture: FormulaPicture, file: String)] = [:]
        let source = answer.lines

        func append(_ line: TypedText.Line) {
            let isBlank = line.style == .text && line.parts.isEmpty
            if isBlank {
                // One empty line between paragraphs, and none at the ends.
                guard let last = text.lines.last, !(last.style == .text && last.parts.isEmpty) else { return }
            }
            text.lines.append(line)
        }

        var index = 0
        while index < source.count {
            if let table = table(at: index, in: source) {
                for tableLine in table.lines { append(tableLine) }
                index = table.end
                continue
            }
            let line = source[index]
            var new = TypedText.Line(style: line.start.typedStyle, depth: line.depth)
            for piece in line.pieces {
                switch piece {
                case .words(let words):
                    new.parts.append(.init(text: words))
                case .styled(let words, let bold, let italic, let code):
                    new.parts.append(.init(text: words, isBold: bold, isItalic: italic, isCode: code))
                case .link(let label, let destination):
                    new.parts.append(.init(text: label, link: AnswerText.safeLink(destination)))
                case .formula(let tex):
                    var known = drawn[tex]
                    if known == nil, let pictures {
                        if let picture = await pictures.picture(of: tex), let folder,
                           let file = try? folder.addItemFile(picture.data, kind: "formula", type: "pdf") {
                            known = (picture, file)
                            drawn[tex] = known
                        }
                    }
                    if let known {
                        new.parts.append(.init(TypedText.Formula(tex: tex, file: known.file, size: known.picture.size, depth: known.picture.depth)))
                    } else {
                        // A formula that can't be drawn still shows its TeX.
                        new.parts.append(.init(text: fallback(tex, display: line.start == .formula)))
                    }
                }
            }
            new.join()
            append(new)
            index += 1
        }
        while let last = text.lines.last, last.style == .text, last.parts.isEmpty { text.lines.removeLast() }
        return text
    }

    private static func fallback(_ tex: String, display: Bool) -> String {
        display ? "\\[\(tex)\\]" : "\\(\(tex)\\)"
    }

    // MARK: Tables

    private static func hasTable(_ answer: AnswerText) -> Bool {
        let lines = answer.lines
        guard lines.count > 1 else { return false }
        for index in 0..<(lines.count - 1) {
            if tableEnd(at: index, in: lines) != nil { return true }
        }
        return false
    }

    private static func tableEnd(at start: Int, in lines: [AnswerText.Line]) -> Int? {
        guard start + 1 < lines.count, let header = tableCells(lines[start]),
              let dividerCells = tableCells(lines[start + 1]), dividerCells.count == header.count,
              columnAligns(dividerCells) != nil else { return nil }
        var end = start + 2
        while end < lines.count, let cells = tableCells(lines[end]) {
            if columnAligns(cells) != nil { break }
            end += 1
        }
        return end
    }

    /// A Markdown table that starts at this line, as monospaced aligned rows
    /// that fit the width of a pasted text item.
    private static func table(at start: Int, in lines: [AnswerText.Line]) -> (lines: [TypedText.Line], end: Int)? {
        guard start + 1 < lines.count, let header = tableCells(lines[start]),
              let dividerCells = tableCells(lines[start + 1]), dividerCells.count == header.count,
              let aligns = columnAligns(dividerCells) else { return nil }
        var rows = [header]
        var end = start + 2
        while end < lines.count, let cells = tableCells(lines[end]) {
            if columnAligns(cells) != nil { break }
            rows.append(cells)
            end += 1
        }
        let columns = header.count
        let normalized = rows.map { row -> [String] in
            var row = Array(row.prefix(columns))
            while row.count < columns { row.append("") }
            return row
        }
        let codeFont = UIFont.monospacedSystemFont(ofSize: TypedText.codePointSize(for: TypedText().size), weight: .regular)
        let charWidth = ("0" as NSString).size(withAttributes: [.font: codeFont]).width
        let available = PageItem.textWidth - 2 * PageItem.padding
        let budget = max(12, Int((available / max(charWidth, 1)).rounded(.down)))
        let gap = 3
        var widths = (0..<columns).map { column in
            max(3, normalized.map { $0[column].count }.max() ?? 0)
        }
        let room = max(columns * 3, budget - gap * max(columns - 1, 0))
        while widths.reduce(0, +) > room, let widest = widths.indices.max(by: { widths[$0] < widths[$1] }), widths[widest] > 3 {
            widths[widest] -= 1
        }

        func rowLines(_ row: [String]) -> [String] {
            let wrapped = row.enumerated().map { wrap($1, width: widths[$0]) }
            let height = wrapped.map(\.count).max() ?? 1
            return (0..<height).map { number in
                (0..<columns).map { column in
                    pad(number < wrapped[column].count ? wrapped[column][number] : "", width: widths[column], align: aligns[column])
                }.joined(separator: " | ")
            }
        }

        var result: [TypedText.Line] = []
        for line in rowLines(normalized[0]) {
            result.append(TypedText.Line(style: .code, parts: [.init(text: line, isBold: true)]))
        }
        let separator = widths.map { String(repeating: "-", count: $0) }.joined(separator: "-+-")
        result.append(TypedText.Line(style: .code, parts: [.init(text: separator)]))
        for row in normalized.dropFirst() {
            for line in rowLines(row) {
                result.append(TypedText.Line(style: .code, parts: [.init(text: line)]))
            }
        }
        return (result, end)
    }

    private static func tableCells(_ line: AnswerText.Line) -> [String]? {
        guard line.start == .line else { return nil }
        var raw = "", formulas: [String] = []
        for piece in line.pieces {
            switch piece {
            case .words(let words): raw += words
            case .styled(let words, _, _, _): raw += words
            case .link(let label, _): raw += label
            case .formula(let tex):
                raw += "\u{E010}\(formulas.count)\u{E011}"
                formulas.append(TeXSigns.plain(tex))
            }
        }
        let escaped = raw.replacing("\\|", with: "\u{E012}")
        guard escaped.contains("|") else { return nil }
        var content = escaped.trimmingCharacters(in: .whitespaces)
        guard content.contains("|") else { return nil }
        if content.hasPrefix("|") { content.removeFirst() }
        if content.hasSuffix("|") { content.removeLast() }
        let cells = content.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.map { cell in
            var value = String(cell).replacing("\u{E012}", with: "|")
            for (number, tex) in formulas.enumerated() {
                value = value.replacingOccurrences(of: "\u{E010}\(number)\u{E011}", with: tex)
            }
            return value
        }
    }

    private static func columnAligns(_ cells: [String]) -> [ColumnAlign]? {
        guard !cells.isEmpty else { return nil }
        var aligns: [ColumnAlign] = []
        for cell in cells {
            var text = cell
            guard !text.isEmpty else { return nil }
            let left = text.hasPrefix(":"), right = text.hasSuffix(":")
            if left { text.removeFirst() }
            if right, !text.isEmpty { text.removeLast() }
            guard !text.isEmpty, text.allSatisfy({ $0 == "-" }) else { return nil }
            aligns.append(left && right ? .center : right ? .right : .left)
        }
        return aligns
    }

    private static func wrap(_ text: String, width: Int) -> [String] {
        let width = max(width, 1)
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [""] }
        var lines: [String] = [], line = ""
        func add(_ piece: String) {
            if line.isEmpty {
                line = piece
            } else if line.count + 1 + piece.count <= width {
                line += " " + piece
            } else {
                lines.append(line)
                line = piece
            }
        }
        for word in words {
            if word.count <= width {
                add(word)
            } else {
                var start = word.startIndex
                while start < word.endIndex {
                    let end = word.index(start, offsetBy: width, limitedBy: word.endIndex) ?? word.endIndex
                    add(String(word[start..<end]))
                    start = end
                }
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines.isEmpty ? [""] : lines
    }

    private static func pad(_ text: String, width: Int, align: ColumnAlign) -> String {
        let missing = max(width - text.count, 0)
        switch align {
        case .left: return text + String(repeating: " ", count: missing)
        case .right: return String(repeating: " ", count: missing) + text
        case .center:
            let before = missing / 2
            return String(repeating: " ", count: before) + text + String(repeating: " ", count: missing - before)
        }
    }
}
