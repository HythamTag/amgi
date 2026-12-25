//
//  TypedText.swift
//  SubjectsFeature
//

import Foundation

/// Typed words on a page: lines with a style, and stretches that are bold or
/// italic.
struct TypedText: Hashable, Sendable {
    struct Stretch: Hashable, Sendable {
        var text: String
        var isBold = false
        var isItalic = false
    }

    struct Line: Hashable, Sendable {
        var style = LineStyle.text
        var parts: [Stretch] = []

        var text: String { parts.map(\.text).joined() }
        var length: Int { parts.reduce(0) { $0 + $1.text.utf16.count } }
    }

    enum LineStyle: String, Codable, CaseIterable, Sendable {
        case text, heading, bullet, number

        var isList: Bool { self == .bullet || self == .number }
    }

    enum Font: String, Codable, CaseIterable, Sendable {
        case print, hand
    }

    /// The size of a usual line, in the coordinates of `PaperLayout`.
    static let sizes: [Double] = [16, 20, 28, 40]

    var lines: [Line] = []
    var font = Font.print
    var size = 20.0

    init(lines: [Line] = [], font: Font = .print, size: Double = 20) {
        self.lines = lines
        self.font = font
        self.size = size
    }

    init(plain: String) {
        lines = plain.components(separatedBy: .newlines).map { Line(parts: $0.isEmpty ? [] : [Stretch(text: $0)]) }
    }

    /// Without the signs in front of a list.
    var plain: String { lines.map(\.text).joined(separator: "\n") }

    var isEmpty: Bool { plain.allSatisfy(\.isWhitespace) }
}

extension TypedText: Codable {
    private enum CodingKeys: String, CodingKey { case lines, font, size }

    /// A style of a newer version that this one does not know is usual text.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        lines = try values.decode([Line].self, forKey: .lines)
        font = (try? values.decode(Font.self, forKey: .font)) ?? .print
        size = (try? values.decode(Double.self, forKey: .size)) ?? 20
    }
}

extension TypedText.Line: Codable {
    private enum CodingKeys: String, CodingKey { case style, parts }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? values.decode(TypedText.LineStyle.self, forKey: .style)) ?? .text
        parts = try values.decode([TypedText.Stretch].self, forKey: .parts)
    }
}

extension TypedText.Stretch: Codable {
    private enum CodingKeys: String, CodingKey { case text, isBold, isItalic }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        text = try values.decode(String.self, forKey: .text)
        isBold = try values.decodeIfPresent(Bool.self, forKey: .isBold) ?? false
        isItalic = try values.decodeIfPresent(Bool.self, forKey: .isItalic) ?? false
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
            case .text, .heading: ""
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
                Stretch(text: $0.text, isBold: isBold ?? $0.isBold, isItalic: isItalic ?? $0.isItalic)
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
            if let last = joined.last, last.isBold == part.isBold, last.isItalic == part.isItalic {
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
        var html = "", open: LineStyle?
        func tag(_ style: LineStyle) -> String { style == .bullet ? "ul" : "ol" }
        for line in lines {
            if let list = open, list != line.style {
                html += "</\(tag(list))>"
                open = nil
            }
            let text = line.parts.map(\.html).joined()
            switch line.style {
            case .text: html += "<div>\(text.isEmpty ? "<br>" : text)</div>"
            case .heading: html += "<h3>\(text)</h3>"
            case .bullet, .number:
                if open == nil { html += "<\(tag(line.style))>" }
                open = line.style
                html += "<li>\(text)</li>"
            }
        }
        if let open { html += "</\(tag(open))>" }
        return html
    }
}

private extension TypedText.Stretch {
    var html: String {
        var html = text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        if isItalic { html = "<i>\(html)</i>" }
        if isBold { html = "<b>\(html)</b>" }
        return html
    }
}
