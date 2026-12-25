//
//  AnswerText.swift
//  Handwriting
//

import Foundation

/// The answer of an assistant: lines with formulas between the words. What it
/// uses to make words bold or large is left out.
package struct AnswerText: Equatable, Sendable {
    package enum Piece: Equatable, Sendable { case words(String), formula(String) }

    package enum Start: Equatable, Sendable {
        case line, bullet, number(Int)
        /// One formula with its own line.
        case formula
    }

    package struct Line: Equatable, Sendable {
        package var start = Start.line
        package var pieces: [Piece] = []
    }

    package private(set) var lines: [Line] = []

    package init(_ text: String) {
        var line = Line()
        /// Closes the line that is being put together.
        func end() {
            if let done = Self.finished(line) { lines.append(done) }
            line = Line()
        }
        for part in Self.parts(of: text) {
            switch part {
            case .own(let tex):
                end()
                lines.append(Line(start: .formula, pieces: [.formula(tex)]))
            case .formula(let tex): line.pieces.append(.formula(tex))
            case .words(let words):
                for (number, row) in words.components(separatedBy: "\n").enumerated() {
                    if number > 0 { end() }
                    if !row.isEmpty { line.pieces.append(.words(row)) }
                }
            }
        }
        end()
    }

    package var isEmpty: Bool { lines.isEmpty }

    // MARK: Reading

    private enum Part { case words(String), formula(String), own(String) }

    /// Cuts it at the signs that say “here is a formula”.
    private static func parts(of text: String) -> [Part] {
        var parts: [Part] = [], words = "", rest = Substring(text.replacing("\r\n", with: "\n").replacing("\\$", with: "\u{E000}"))
        func found(_ start: String, _ end: String) -> String? {
            guard rest.hasPrefix(start), let close = rest.dropFirst(start.count).range(of: end) else { return nil }
            let tex = rest[rest.index(rest.startIndex, offsetBy: start.count)..<close.lowerBound]
            // A formula never goes over an empty line, and one dollar can be money.
            guard !tex.allSatisfy(\.isWhitespace), !tex.contains("\n\n") else { return nil }
            if start == "$" {
                let next = close.upperBound < rest.endIndex ? rest[close.upperBound] : " "
                guard !tex.contains("\n"), tex.first?.isWhitespace == false, tex.last?.isWhitespace == false, !next.isNumber else { return nil }
            }
            rest = rest[close.upperBound...]
            return tex.replacing("\n", with: " ").replacing("\u{E000}", with: "\\$").trimmingCharacters(in: .whitespaces)
        }
        func add(_ part: Part) {
            if !words.isEmpty { parts.append(.words(plain(words))) }
            words = ""
            parts.append(part)
        }
        while let first = rest.first {
            if first == "$" || first == "\\" {
                if let tex = found("$$", "$$") ?? found("\\[", "\\]") {
                    add(.own(tex))
                    continue
                }
                if let tex = found("\\(", "\\)") ?? found("$", "$") {
                    add(.formula(tex))
                    continue
                }
            }
            words.append(first)
            rest = rest.dropFirst()
        }
        if !words.isEmpty { parts.append(.words(plain(words))) }
        return parts
    }

    private static func plain(_ words: String) -> String {
        words.replacing("**", with: "").replacing("`", with: "").replacing("\u{E000}", with: "$")
    }

    /// With the sign in front of a list as its start. `nil` for an empty line.
    private static func finished(_ line: Line) -> Line? {
        var line = line
        if case .words(let words)? = line.pieces.first {
            var rest = words.drop(while: \.isWhitespace)
            if let sign = rest.prefixMatch(of: /[-*•]\s+/) {
                line.start = .bullet
                rest = rest[sign.range.upperBound...]
            } else if let sign = rest.prefixMatch(of: /(\d{1,2})[.)]\s+/), let number = Int(sign.output.1) {
                line.start = .number(number)
                rest = rest[sign.range.upperBound...]
            } else if let sign = rest.prefixMatch(of: /#{1,6}\s+/) {
                rest = rest[sign.range.upperBound...]
            }
            line.pieces[0] = .words(String(rest))
        }
        if case .words(let words)? = line.pieces.last {
            line.pieces[line.pieces.count - 1] = .words(String(words.reversed().drop(while: \.isWhitespace).reversed()))
        }
        line.pieces.removeAll { $0 == .words("") }
        // The full stop after a formula with its own line, or a line between two parts.
        let isEmpty = line.pieces.allSatisfy { piece in
            if case .words(let words) = piece { words.allSatisfy { $0.isPunctuation || $0.isWhitespace } } else { false }
        }
        return isEmpty ? nil : line
    }

    // MARK: Writing

    /// For the web view of a card. Nothing of the answer can be a tag there.
    package var html: String {
        var html = "", open: String?
        func close(for tag: String?) {
            if let open, open != tag { html += "</\(open)>" }
            if open != tag { open = nil }
        }
        for line in lines {
            let text = line.pieces.map { piece in
                switch piece {
                case .words(let words): Self.escaped(words)
                case .formula(let tex): line.start == .formula ? "\\[\(Self.escaped(tex))\\]" : "\\(\(Self.escaped(tex))\\)"
                }
            }.joined()
            switch line.start {
            case .line, .formula:
                close(for: nil)
                html += "<p>\(text)</p>"
            case .bullet:
                close(for: "ul")
                if open == nil { html += "<ul>" }
                open = "ul"
                html += "<li>\(text)</li>"
            case .number(let number):
                close(for: "ol")
                if open == nil { html += "<ol>" }
                open = "ol"
                html += "<li value=\"\(number)\">\(text)</li>"
            }
        }
        close(for: nil)
        return html
    }

    /// For a field of a card, where the signs of a list are typed.
    package var forCard: String {
        lines.map { line in
            let sign = switch line.start {
            case .line, .formula: ""
            case .bullet: "• "
            case .number(let number): "\(number). "
            }
            return sign + line.pieces.map { piece in
                switch piece {
                case .words(let words): words
                case .formula(let tex): line.start == .formula ? "\\[\(tex)\\]" : "\\(\(tex)\\)"
                }
            }.joined()
        }.joined(separator: "\n")
    }

    package static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }
}
