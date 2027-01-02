//
//  TypedText.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting

/// Typed words on a page: lines with a style, stretches that are bold or
/// italic, and formulas between the words.
struct TypedText: Hashable, Sendable {
    /// A formula as it was drawn first, black on nothing.
    struct Formula: Codable, Hashable, Sendable {
        var tex: String
        /// A PDF in the folder of the document.
        var file: String
        /// Of the picture, for letters of the size `FormulaPage.size`.
        var size: CGSize
        /// How much of it lies below the line.
        var depth: CGFloat
    }

    struct Stretch: Hashable, Sendable {
        /// Stands for a formula among the letters, as in UIKit.
        static let formulaSign = "\u{FFFC}"

        var text: String
        var isBold = false
        var isItalic = false
        var isCode = false
        var link: String?
        /// Then `text` is only its sign.
        var formula: Formula?

        init(text: String, isBold: Bool = false, isItalic: Bool = false, isCode: Bool = false, link: String? = nil) {
            self.text = text
            self.isBold = isBold
            self.isItalic = isItalic
            self.isCode = isCode
            self.link = link
        }

        init(_ formula: Formula) {
            text = Self.formulaSign
            self.formula = formula
        }
    }

    struct Line: Hashable, Sendable {
        var style = LineStyle.text
        var depth = 0
        var parts: [Stretch] = []

        var text: String { parts.map(\.text).joined() }
        var length: Int { parts.reduce(0) { $0 + $1.text.utf16.count } }
    }

    enum LineStyle: String, Codable, CaseIterable, Sendable {
        case text, heading, bullet, number, quote, code

        var isList: Bool { self == .bullet || self == .number }
    }

    /// The size of a usual line, in the coordinates of `PaperLayout`.
    static let sizes: [Double] = [16, 20, 28, 40]

    var lines: [Line] = []
    var font = Letters.print
    var size = 20.0
    /// Lists stay at the left, where their signs are.
    var side = TextSide.left

    init(lines: [Line] = [], font: Letters = .print, size: Double = 20) {
        self.lines = lines
        self.font = font
        self.size = size
    }

    init(plain: String) {
        lines = plain.components(separatedBy: .newlines).map { Line(parts: $0.isEmpty ? [] : [Stretch(text: $0)]) }
    }

    /// Without the signs in front of a list, and with LaTeX for each formula.
    var plain: String { words { $0 } }

    /// `formula` writes what stands for a formula.
    func words(_ formula: (_ tex: String) -> String) -> String {
        lines.map { line in line.parts.map { part in part.formula.map { formula($0.tex) } ?? part.text }.joined() }.joined(separator: "\n")
    }

    /// In reading order.
    var formulas: [Formula] { lines.flatMap(\.parts).compactMap(\.formula) }

    /// Words with lists as they look, and formulas as a card wants them.
    var forCard: String {
        zip(signs, lines).map { sign, line in
            let prefix = line.style == .quote
                ? String(repeating: ">", count: max(line.depth, 1)) + " "
                : sign
            return prefix + line.parts.map { part in
                part.formula.map { "\\(\($0.tex)\\)" } ?? part.link.map { "\(part.text) (\($0))" } ?? part.text
            }.joined()
        }.joined(separator: "\n")
    }

    var isEmpty: Bool { plain.allSatisfy(\.isWhitespace) }
}

extension TypedText: Codable {
    private enum CodingKeys: String, CodingKey { case lines, font, size, side }

    /// A style of a newer version that this one does not know is usual text.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        lines = try values.decode([Line].self, forKey: .lines)
        font = (try? values.decode(Letters.self, forKey: .font)) ?? .print
        size = (try? values.decode(Double.self, forKey: .size)) ?? 20
        side = (try? values.decode(TextSide.self, forKey: .side)) ?? .left
    }
}

extension TypedText.Line: Codable {
    private enum CodingKeys: String, CodingKey { case style, depth, parts }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? values.decode(TypedText.LineStyle.self, forKey: .style)) ?? .text
        depth = (try? values.decode(Int.self, forKey: .depth)) ?? 0
        parts = try values.decode([TypedText.Stretch].self, forKey: .parts)
    }
}

extension TypedText.Stretch: Codable {
    private enum CodingKeys: String, CodingKey { case text, isBold, isItalic, isCode, link, formula }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        text = try values.decode(String.self, forKey: .text)
        isBold = try values.decodeIfPresent(Bool.self, forKey: .isBold) ?? false
        isItalic = try values.decodeIfPresent(Bool.self, forKey: .isItalic) ?? false
        isCode = try values.decodeIfPresent(Bool.self, forKey: .isCode) ?? false
        link = try values.decodeIfPresent(String.self, forKey: .link)
        formula = try? values.decode(TypedText.Formula.self, forKey: .formula)
    }
}

// MARK: Places

/// On screen a list has signs in front of its lines, "•" or "1.". They are not
/// part of the text. Places on screen count them, as UIKit does, in UTF-16.
extension TypedText {
    struct Place: Equatable, Sendable {
        var line: Int
        /// In the text of the line, without its sign.
        var offset: Int
    }

    /// What stands in front of each line on screen.
    var signs: [String] {
        var number = 0
        return lines.map { line in
            number = line.style == .number ? number + 1 : 0
            return switch line.style {
            case .text, .heading, .quote, .code: ""
            case .bullet: "•\t"
            case .number: "\(number).\t"
            }
        }
    }

    /// The style of a line on screen by its sign, and how long the sign is.
    static func sign(of line: String) -> (style: LineStyle, length: Int)? {
        if line.hasPrefix("•\t") { return (.bullet, 2) }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(".\t") else { return nil }
        return (.number, digits.count + 2)
    }

    /// Everything on screen, with the signs.
    var shown: String { zip(signs, lines).map { $0 + $1.text }.joined(separator: "\n") }

    func offset(of place: Place) -> Int {
        guard lines.indices.contains(place.line) else { return shown.utf16.count }
        let signs = signs.map(\.utf16.count)
        let before = (0..<place.line).reduce(0) { $0 + signs[$1] + lines[$1].length + 1 }
        return before + signs[place.line] + min(max(place.offset, 0), lines[place.line].length)
    }

    func place(at offset: Int) -> Place {
        var rest = max(offset, 0)
        for (number, sign) in signs.map(\.utf16.count).enumerated() {
            let length = sign + lines[number].length
            if rest <= length { return Place(line: number, offset: max(rest - sign, 0)) }
            rest -= length + 1
        }
        return Place(line: max(lines.count - 1, 0), offset: lines.last?.length ?? 0)
    }
}

// MARK: Changes

extension TypedText {
    /// The return key. A list goes on; an empty line of a list ends it, and
    /// below a heading comes usual text.
    mutating func breakLine(at place: Place) -> Place {
        guard lines.indices.contains(place.line) else {
            lines.append(Line())
            return Place(line: lines.count - 1, offset: 0)
        }
        let line = lines[place.line]
        if line.style.isList, line.length == 0 {
            lines[place.line].style = .text
            return Place(line: place.line, offset: 0)
        }
        let (head, tail) = line.split(at: place.offset)
        lines[place.line].parts = head
        // In front of a heading the empty line is the usual one.
        let isWholeBelow = line.style == .heading && place.offset == 0
        if isWholeBelow { lines[place.line].style = .text }
        let style: LineStyle = line.style.isList || isWholeBelow ? line.style : .text
        lines.insert(Line(style: style, parts: tail), at: place.line + 1)
        return Place(line: place.line + 1, offset: 0)
    }

    /// The lines of a list, or usual ones again when all of them were it.
    mutating func toggle(_ style: LineStyle, in chosen: ClosedRange<Int>) {
        if lines.isEmpty { lines = [Line()] }
        let chosen = chosen.clamped(to: 0...(lines.count - 1))
        let isOn = chosen.allSatisfy { lines[$0].style == style }
        for number in chosen { lines[number].style = isOn ? .text : style }
    }

    /// Puts a formula at a place, or instead of the one right before it.
    /// Returns the place behind it.
    mutating func put(_ formula: Formula, at place: Place, replaces: Bool) -> Place {
        if lines.isEmpty { lines = [Line()] }
        let number = min(max(place.line, 0), lines.count - 1)
        var (head, tail) = lines[number].split(at: place.offset)
        if replaces, head.last?.formula != nil { head.removeLast() }
        head.append(Stretch(formula))
        lines[number].parts = head + tail
        return Place(line: number, offset: head.reduce(0) { $0 + $1.text.utf16.count })
    }

    /// The formula right before a place, or else right behind it.
    func formula(at place: Place) -> (formula: Formula, end: Place)? {
        guard lines.indices.contains(place.line) else { return nil }
        let (head, tail) = lines[place.line].split(at: place.offset)
        let start = head.reduce(0) { $0 + $1.text.utf16.count }
        if let formula = head.last?.formula { return (formula, Place(line: place.line, offset: start)) }
        return tail.first?.formula.map { ($0, Place(line: place.line, offset: start + 1)) }
    }

    /// Puts `block` in place of `range` on screen. Returns the new words and
    /// where the cursor goes after them.
    func inserting(_ block: TypedText, at range: NSRange) -> (text: TypedText, cursor: Int) {
        guard !lines.isEmpty else {
            var new = block
            if new.lines.isEmpty { new.lines = [Line()] }
            let last = new.lines.count - 1
            return (new, new.offset(of: Place(line: last, offset: new.lines[last].length)))
        }
        let total = shown.utf16.count
        let location = min(max(range.location, 0), total)
        let end = min(max(range.location + range.length, location), total)
        let from = place(at: location), to = place(at: end)
        let startLine = lines[from.line], endLine = lines[to.line]
        let head = startLine.split(at: from.offset).head
        let tail = endLine.split(at: to.offset).tail
        let before = Array(lines[..<from.line]), after = Array(lines[(to.line + 1)...])
        let headLength = head.reduce(0) { $0 + $1.text.utf16.count }

        // One usual line goes into the line where the cursor is.
        if block.lines.count == 1, block.lines[0].style == .text {
            var line = startLine
            line.parts = head + block.lines[0].parts + tail
            line.join()
            var new = self
            new.lines = before + [line] + after
            return (new, new.offset(of: Place(line: from.line, offset: headLength + block.lines[0].length)))
        }

        var new = self
        if block.lines.isEmpty {
            var line = startLine
            line.parts = head + tail
            line.join()
            new.lines = before + [line] + after
            return (new, new.offset(of: Place(line: from.line, offset: headLength)))
        }

        var result = before
        if !head.isEmpty {
            var line = startLine
            line.parts = head
            line.join()
            result.append(line)
        }
        result.append(contentsOf: block.lines)
        let cursorLine = result.count - 1
        if !tail.isEmpty {
            var line = endLine
            line.parts = tail
            line.join()
            result.append(line)
        }
        result.append(contentsOf: after)
        new.lines = result
        return (new, new.offset(of: Place(line: cursorLine, offset: block.lines.last?.length ?? 0)))
    }

    /// Makes a stretch on screen bold or italic, or takes that away.
    func with(isBold: Bool?, isItalic: Bool?, in range: NSRange) -> TypedText {
        let from = place(at: range.location), to = place(at: range.location + range.length)
        var new = self
        for number in lines.indices where number >= from.line && number <= to.line {
            let start = number == from.line ? from.offset : 0
            let end = number == to.line ? to.offset : lines[number].length
            let (head, rest) = lines[number].split(at: start)
            let (chosen, tail) = Line(parts: rest).split(at: end - start)
            new.lines[number].parts = head + chosen.map {
                var part = $0
                part.isBold = isBold ?? $0.isBold
                part.isItalic = isItalic ?? $0.isItalic
                return part
            } + tail
            new.lines[number].join()
        }
        return new
    }
}

extension TypedText.Line {
    /// `offset` in UTF-16. A sign that it would cut stays whole.
    func split(at offset: Int) -> (head: [TypedText.Stretch], tail: [TypedText.Stretch]) {
        var head: [TypedText.Stretch] = [], tail: [TypedText.Stretch] = []
        var rest = max(offset, 0)
        for part in parts {
            let length = part.text.utf16.count
            if rest >= length {
                head.append(part)
            } else if rest == 0 {
                tail.append(part)
            } else {
                let units = part.text.utf16
                let cut = units.index(units.startIndex, offsetBy: rest).samePosition(in: part.text) ?? part.text.endIndex
                var first = part, second = part
                first.text = String(part.text[..<cut])
                second.text = String(part.text[cut...])
                if !first.text.isEmpty { head.append(first) }
                if !second.text.isEmpty { tail.append(second) }
            }
            rest = max(rest - length, 0)
        }
        return (head, tail)
    }

    /// Neighbours that look the same are one stretch.
    mutating func join() {
        parts = parts.reduce(into: []) { joined, part in
            guard !part.text.isEmpty else { return }
            if let last = joined.last, last.isBold == part.isBold, last.isItalic == part.isItalic,
               last.isCode == part.isCode, last.link == part.link, last.formula == nil, part.formula == nil {
                joined[joined.count - 1].text += part.text
            } else {
                joined.append(part)
            }
        }
    }
}

// MARK: Cards

extension TypedText {
    /// For the side of a card.
    var html: String {
        var result = AnswerText.HTMLBlocks()
        for line in lines {
            let text = line.style == .code ? line.parts.map(\.text).joined() : line.parts.map(\.html).joined()
            switch line.style {
            case .bullet, .number: result.listItem(text, ordered: line.style == .number, depth: line.depth)
            case .code: result.code(text)
            case .quote: result.quote(text, depth: line.depth)
            case .text: result.block("<div>\(text.isEmpty ? "<br>" : text)</div>")
            case .heading: result.block("<h3>\(text)</h3>")
            }
        }
        return result.finish()
    }
}

private extension TypedText.Stretch {
    var html: String {
        var html = AnswerText.escaped(formula.map { "\\(\($0.tex)\\)" } ?? text)
        if isCode { html = "<code>\(html)</code>" }
        if isItalic { html = "<i>\(html)</i>" }
        if isBold { html = "<b>\(html)</b>" }
        if let link, let destination = AnswerText.safeLink(link) {
            let href = AnswerText.escapedAttribute(destination)
            html = "<a href=\"\(href)\">\(html)</a>"
        }
        return html
    }
}
