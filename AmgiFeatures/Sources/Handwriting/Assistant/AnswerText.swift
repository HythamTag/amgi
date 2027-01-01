//
//  AnswerText.swift
//  Handwriting
//

import Foundation

/// An assistant answer parsed into safe, typed text, formulas, and common
/// Markdown block and inline styles.
package struct AnswerText: Equatable, Sendable {
    package enum Piece: Equatable, Sendable {
        case words(String)
        case formula(String)
        case styled(String, bold: Bool, italic: Bool, code: Bool)
        case link(String, String)
    }

    package enum Start: Equatable, Sendable {
        case line, bullet, number(Int)
        /// One formula with its own line.
        case formula
        case heading(Int), quote(Int), code
    }

    package struct Line: Equatable, Sendable {
        package var start = Start.line
        package var depth = 0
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
            case .svg(let svg):
                end()
                lines.append(Line(pieces: [.words(svg)]))
            case .code(let code):
                end()
                for row in code.components(separatedBy: "\n") {
                    lines.append(Line(start: .code, pieces: [.styled(row, bold: false, italic: false, code: true)]))
                }
            case .styled(let text, let bold, let italic, let code):
                for (number, row) in text.components(separatedBy: "\n").enumerated() {
                    if number > 0 { end() }
                    if !row.isEmpty { line.pieces.append(.styled(row, bold: bold, italic: italic, code: code)) }
                }
            case .link(let label, let destination):
                line.pieces.append(.link(label, destination))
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

    private enum Part {
        case words(String), formula(String), own(String), svg(String), code(String)
        case styled(String, bold: Bool, italic: Bool, code: Bool), link(String, String)
    }

    /// Cuts it at the signs that say “here is a formula”.
    private static func parts(of text: String) -> [Part] {
        let protected = fencedCode(text.replacing("\r\n", with: "\n"))
        var parts: [Part] = [], words = "", rest = Substring(protected.text.replacing("\\$", with: "\u{E000}"))
        var bold = false, italic = false, codeDelimiter: String?
        func addWords() {
            guard !words.isEmpty else { return }
            let text = plain(words)
            if bold || italic || codeDelimiter != nil {
                parts.append(.styled(text, bold: bold, italic: italic, code: codeDelimiter != nil))
            } else {
                parts.append(.words(text))
            }
            words = ""
        }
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
            addWords()
            parts.append(part)
        }
        while let first = rest.first {
            if first == "\u{E001}", let end = rest.firstIndex(of: "\u{E002}") {
                let marker = String(rest[...end])
                if let value = protected.blocks[marker] {
                    add(.code(value))
                    rest = rest[rest.index(after: end)...]
                    continue
                }
            }
            if rest.prefix(4).lowercased() == "<svg", let end = rest.range(of: "</svg>", options: .caseInsensitive) {
                add(.svg(String(rest[..<end.upperBound])))
                rest = rest[end.upperBound...]
                continue
            }
            if codeDelimiter == nil, first == "[", let link = link(at: rest) {
                add(.link(link.label, link.destination))
                rest = rest.dropFirst(link.count)
                continue
            }
            if first == "`" {
                let ticks = String(rest.prefix(while: { $0 == "`" }))
                if (codeDelimiter == nil || codeDelimiter == ticks),
                   let close = rest.dropFirst(ticks.count).range(of: ticks) {
                    addWords()
                    codeDelimiter = codeDelimiter == nil ? ticks : nil
                    rest = rest[close.upperBound...]
                    continue
                }
            }
            if codeDelimiter == nil, let marker = emphasisMarker(at: rest, bold: bold, italic: italic) {
                addWords()
                if marker.count == 3 {
                    bold.toggle()
                    italic.toggle()
                } else if marker == "**" || marker == "__" {
                    bold.toggle()
                } else {
                    italic.toggle()
                }
                rest = rest.dropFirst(marker.count)
                continue
            }
            if codeDelimiter == nil, first == "$" || first == "\\" {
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
        addWords()
        return parts
    }

    private static func plain(_ words: String) -> String {
        words.replacing("\u{E000}", with: "$")
    }

    private static func fencedCode(_ text: String) -> (text: String, blocks: [String: String]) {
        var output: [String] = [], blocks: [String: String] = [], code: [String] = []
        var fence: (character: Character, count: Int)?

        func delimiter(_ row: String) -> (Character, Int)? {
            let text = row.drop(while: \.isWhitespace)
            guard let first = text.first, first == "`" || first == "~" else { return nil }
            let count = text.prefix(while: { $0 == first }).count
            return count >= 3 ? (first, count) : nil
        }

        func marker() -> String {
            let value = "\u{E001}code\(blocks.count)\u{E002}"
            blocks[value] = code.joined(separator: "\n")
            code = []
            return value
        }

        for row in text.components(separatedBy: "\n") {
            if let currentFence = fence {
                let trimmed = row.drop(while: \.isWhitespace)
                let count = trimmed.prefix(while: { $0 == currentFence.character }).count
                if count >= currentFence.count, trimmed.dropFirst(count).allSatisfy(\.isWhitespace) {
                    output.append(marker())
                    fence = nil
                } else {
                    code.append(row)
                }
            } else if let found = delimiter(row) {
                fence = (found.0, found.1)
            } else {
                output.append(row)
            }
        }
        if fence != nil { output.append(marker()) }
        return (output.joined(separator: "\n"), blocks)
    }

    private static func link(at rest: Substring) -> (label: String, destination: String, count: Int)? {
        let source = String(rest)
        guard source.first == "[", let labelEnd = source.range(of: "]("),
              let end = source[labelEnd.upperBound...].firstIndex(of: ")")
        else { return nil }
        let label = String(source[source.index(after: source.startIndex)..<labelEnd.lowerBound])
        let destination = String(source[labelEnd.upperBound..<end])
        guard !label.contains("\n"), !destination.contains(where: \.isWhitespace) else { return nil }
        return (label, destination, source.distance(from: source.startIndex, to: source.index(after: end)))
    }

    private static func emphasisMarker(at rest: Substring, bold: Bool, italic: Bool) -> String? {
        let markers = ["***", "**", "__", "*", "_"]
        for marker in markers where rest.hasPrefix(marker) {
            guard let close = rest.dropFirst(marker.count).range(of: marker) else { continue }
            let after = rest.dropFirst(marker.count)
            let isClosing = marker.count == 3 ? bold && italic : marker.count == 2 ? bold : italic
            if !isClosing, after.first?.isWhitespace == true { continue }
            guard close.lowerBound > after.startIndex else { continue }
            return marker
        }
        return nil
    }

    private static func text(of piece: Piece) -> String? {
        switch piece {
        case .words(let text), .styled(let text, _, _, _): text
        case .link(let label, _): label
        case .formula: nil
        }
    }

    private static func replacingText(in piece: Piece, with text: String) -> Piece {
        switch piece {
        case .words: .words(text)
        case .styled(_, let bold, let italic, let code): .styled(text, bold: bold, italic: italic, code: code)
        case .link(_, let destination): .link(text, destination)
        case .formula(let tex): .formula(tex)
        }
    }

    /// With the sign in front of a list as its start. `nil` for an empty line.
    private static func finished(_ line: Line) -> Line? {
        var line = line
        if let first = line.pieces.first, let words = text(of: first) {
            var rest = words.drop(while: \.isWhitespace)
            line.depth = (words.count - rest.count) / 2
            let hashes = rest.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), rest.dropFirst(hashes).first?.isWhitespace == true {
                line.start = .heading(hashes)
                rest = rest.dropFirst(hashes).drop(while: \.isWhitespace)
            } else if rest.first == ">" {
                var depth = 0
                while rest.first == ">" {
                    depth += 1
                    rest = rest.dropFirst().drop(while: \.isWhitespace)
                }
                line.start = .quote(depth)
                line.depth = depth
            } else if let sign = rest.prefixMatch(of: /[-*+•]\s+/) {
                line.start = .bullet
                rest = rest[sign.range.upperBound...]
            } else if let sign = rest.prefixMatch(of: /(\d+)[.)]\s+/), let number = Int(sign.output.1) {
                line.start = .number(number)
                rest = rest[sign.range.upperBound...]
            }
            line.pieces[0] = replacingText(in: first, with: String(rest))
        }
        if let last = line.pieces.last, let words = text(of: last) {
            line.pieces[line.pieces.count - 1] = replacingText(in: last, with: String(words.reversed().drop(while: \.isWhitespace).reversed()))
        }
        line.pieces.removeAll { text(of: $0) == "" }
        // The full stop after a formula with its own line, or a line between two parts.
        let isEmpty = line.pieces.allSatisfy { piece in
            if let words = text(of: piece) { words.allSatisfy { $0.isPunctuation || $0.isWhitespace } } else { false }
        }
        let isTableRow = line.start == .line && line.pieces.contains { text(of: $0)?.contains("|") == true }
        return isEmpty && !isTableRow ? nil : line
    }

    // MARK: Writing

    /// For the web view of a card. Nothing of the answer can be a tag there.
    package var html: String {
        var html = "", listTypes: [String] = [], quoteDepth = 0, inCode = false
        var index = 0
        func closeLists() {
            while let list = listTypes.popLast() { html += "</li></\(list)>" }
        }
        func closeQuotes() {
            while quoteDepth > 0 {
                html += "</blockquote>"
                quoteDepth -= 1
            }
        }
        func closeCode() {
            if inCode { html += "</code></pre>"; inCode = false }
        }
        func closeBlocks() {
            closeLists()
            closeQuotes()
            closeCode()
        }
        while index < lines.count {
            let line = lines[index]
            if Self.hasTableSeparator(line), index + 1 < lines.count {
                let tableLines = lines[index...].prefix(while: Self.hasTableSeparator)
                if tableLines.count >= 2 {
                    let parsed = tableLines.map(Self.cells)
                    if parsed.count >= 2,
                       parsed[1].allSatisfy({ $0.count == 1 && Self.isDivider($0[0]) }),
                       parsed[0].count == parsed[1].count,
                       parsed.dropFirst(2).allSatisfy({ $0.count == parsed[0].count }) {
                        closeBlocks()
                        var table = "<div class=\"answer-table\"><table dir=\"auto\"><thead><tr>"
                        table += parsed[0].map { "<th dir=\"auto\">\(Self.render($0))</th>" }.joined()
                        table += "</tr></thead><tbody>"
                        table += parsed.dropFirst(2).map { row in
                            "<tr>" + row.map { "<td dir=\"auto\">\(Self.render($0))</td>" }.joined() + "</tr>"
                        }.joined()
                        table += "</tbody></table></div>"
                        html += table
                        index += tableLines.count
                        continue
                    }
                }
            }
            let text = Self.render(line.pieces, displayed: line.start == .formula)
            switch line.start {
            case .line, .formula:
                closeBlocks()
                html += "<p dir=\"auto\">\(text)</p>"
            case .bullet:
                closeQuotes()
                closeCode()
                Self.appendListItem(text, type: "ul", depth: line.depth, lists: &listTypes, html: &html)
            case .number(let number):
                closeQuotes()
                closeCode()
                Self.appendListItem(text, type: "ol", depth: line.depth, value: number, lists: &listTypes, html: &html)
            case .heading(let level):
                closeBlocks()
                html += "<h\(level) dir=\"auto\">\(text)</h\(level)>"
            case .quote(let depth):
                closeLists()
                closeCode()
                while quoteDepth > depth { html += "</blockquote>"; quoteDepth -= 1 }
                while quoteDepth < depth { html += "<blockquote>"; quoteDepth += 1 }
                html += "<p dir=\"auto\">\(text)</p>"
            case .code:
                closeLists()
                closeQuotes()
                if !inCode { html += "<pre><code>"; inCode = true }
                html += line.pieces.map { Self.text(of: $0).map(Self.escaped) ?? "" }.joined() + "\n"
            }
            index += 1
        }
        closeBlocks()
        return html
    }

    private static func hasTableSeparator(_ line: Line) -> Bool {
        line.start == .line && line.pieces.contains { text(of: $0)?.contains("|") == true }
    }

    private static func cells(_ line: Line) -> [[Piece]] {
        var cells: [[Piece]] = [[]]
        for piece in line.pieces {
            switch piece {
            case .formula, .link:
                cells[cells.count - 1].append(piece)
            case .words, .styled:
                guard let words = text(of: piece) else { continue }
                for (index, part) in words.split(separator: "|", omittingEmptySubsequences: false).enumerated() {
                    if index > 0 { cells.append([]) }
                    let clean = part.trimmingCharacters(in: .whitespaces)
                    if !clean.isEmpty { cells[cells.count - 1].append(replacingText(in: piece, with: clean)) }
                }
            }
        }
        if cells.first?.isEmpty == true { cells.removeFirst() }
        if cells.last?.isEmpty == true { cells.removeLast() }
        return cells
    }

    private static func isDivider(_ piece: Piece) -> Bool {
        guard let words = text(of: piece) else { return false }
        return words.wholeMatch(of: /:?-{3,}:?/) != nil
    }

    private static func appendListItem(
        _ text: String, type: String, depth: Int, value: Int? = nil, lists: inout [String], html: inout String
    ) {
        let depth = min(max(depth, 0), lists.count)
        while lists.count > depth + 1 {
            if let list = lists.popLast() { html += "</li></\(list)>" }
        }
        if lists.count == depth + 1 {
            if lists.last == type {
                html += "</li>"
            } else if let list = lists.popLast() {
                html += "</li></\(list)>"
            }
        }
        while lists.count < depth + 1 {
            html += "<\(type)>"
            lists.append(type)
        }
        let numbered = value.map { " value=\"\($0)\"" } ?? ""
        html += "<li dir=\"auto\"\(numbered)>\(text)"
    }

    private static func render(_ pieces: [Piece], displayed: Bool = false) -> String {
        pieces.map { piece in
            switch piece {
            case .words(let words): rich(words)
            case .formula(let tex): displayed ? "\\[\(escaped(tex))\\]" : "\\(\(escaped(tex))\\)"
            case .styled(let words, let bold, let italic, let code):
                var result = code ? "<code>\(escaped(words))</code>" : rich(words)
                if italic { result = "<em>\(result)</em>" }
                if bold { result = "<strong>\(result)</strong>" }
                result
            case .link(let label, let destination):
                guard let destination = safeLink(destination) else { return "\(rich(label)) (\(escaped(destination)))" }
                "<a href=\"\(escapedAttribute(destination))\">\(rich(label))</a>"
            }
        }.joined()
    }

    /// For a field of a card, where the signs of a list are typed.
    package var forCard: String {
        lines.map { line in
            let sign = switch line.start {
            case .line, .formula, .heading, .code: ""
            case .quote(let depth): String(repeating: ">", count: max(depth, 1)) + " "
            case .bullet: String(repeating: " ", count: line.depth * 2) + "• "
            case .number(let number): String(repeating: " ", count: line.depth * 2) + "\(number). "
            }
            return sign + line.pieces.map { piece in
                switch piece {
                case .words(let words): words
                case .formula(let tex): line.start == .formula ? "\\[\(tex)\\]" : "\\(\(tex)\\)"
                case .styled(let words, _, _, _): words
                case .link(let label, let destination): "\(label) (\(destination))"
                }
            }.joined()
        }.joined(separator: "\n")
    }

    package static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }

    package static func safeLink(_ destination: String) -> String? {
        guard let components = URLComponents(string: destination),
              let scheme = components.scheme?.lowercased(),
              ["http", "https", "mailto"].contains(scheme),
              components.user == nil, components.password == nil,
              (scheme == "mailto" ? !components.path.isEmpty : components.host != nil)
        else { return nil }
        return components.url?.absoluteString
    }

    /// Renders safe inline markup, tables, and SVG without treating arbitrary
    /// answer text as HTML.
    package static func rich(_ text: String) -> String {
        if let first = text.range(of: "<svg", options: .caseInsensitive),
           let end = text.range(of: "</svg>", options: .caseInsensitive, range: first.lowerBound..<text.endIndex) {
            let before = String(text[..<first.lowerBound])
            let svg = String(text[first.lowerBound..<end.upperBound])
            let after = String(text[end.upperBound...])
            return escaped(before) + (safeSVG(svg).map { $0 } ?? escaped(svg)) + rich(after)
        }
        if let colored = coloredText(text) { return colored }
        let rows = text.components(separatedBy: "\n").filter { !$0.isEmpty }
        let looksLikeTable = rows.count >= 2 &&
            rows.allSatisfy { $0.contains("|") } &&
            rows[1].split(separator: "|").allSatisfy { $0.contains(where: { $0 == "-" }) }
        guard looksLikeTable else { return escaped(text) }
        let parsed = rows.map(Self.tableCells)
        guard parsed[1].allSatisfy({ $0.wholeMatch(of: /:?-{3,}:?/) != nil }),
              parsed[0].count == parsed[1].count,
              parsed.dropFirst(2).allSatisfy({ $0.count == parsed[0].count })
        else { return escaped(text) }
        guard parsed.count >= 2 else { return escaped(text) }
        let header = parsed[0], body = parsed.dropFirst(2)
        var table = "<table><thead><tr>"
        table += header.map { "<th>\(rich($0))</th>" }.joined()
        table += "</tr></thead><tbody>"
        table += body.map { row in "<tr>" + row.map { "<td>\(rich($0))</td>" }.joined() + "</tr>" }.joined()
        table += "</tbody></table>"
        return table
    }

    private struct SVGTag {
        let name: String
        let isClosing: Bool
        let isSelfClosing: Bool
        let attributes: [(String, String)]
    }

    private static let svgTags: Set<String> = [
        "svg", "g", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon",
        "text", "tspan", "title", "desc", "defs", "linearGradient", "radialGradient", "stop", "clipPath", "marker",
    ]

    private static let svgAttributes: Set<String> = [
        "xmlns", "width", "height", "viewBox", "x", "y", "cx", "cy", "r", "rx", "ry", "x1", "y1", "x2", "y2",
        "d", "points", "fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "fill-rule", "clip-rule",
        "opacity", "fill-opacity", "stroke-opacity", "transform", "gradientTransform", "gradientUnits", "clipPathUnits",
        "offset", "stop-color", "stop-opacity", "font-size", "font-weight", "font-family", "text-anchor", "id", "clip-path",
        "marker-start", "marker-mid", "marker-end", "markerWidth", "markerHeight", "markerUnits", "refX", "refY", "orient",
    ]

    private static func safeSVG(_ source: String) -> String? {
        var result = "", cursor = source.startIndex, stack: [String] = []
        var rootSeen = false, rootClosed = false, skippedDepth = 0
        while cursor < source.endIndex {
            guard let start = source[cursor...].firstIndex(of: "<") else {
                if skippedDepth == 0 { result += escaped(String(source[cursor...])) }
                cursor = source.endIndex
                break
            }
            if cursor < start, skippedDepth == 0 { result += escaped(String(source[cursor..<start])) }
            if source[start...].hasPrefix("<!--"),
               let end = source.range(of: "-->", options: [], range: start..<source.endIndex) {
                cursor = end.upperBound
                continue
            }
            guard let end = source[source.index(after: start)...].firstIndex(of: ">"),
                  let tag = svgTag(source[source.index(after: start)..<end])
            else { return nil }
            cursor = source.index(after: end)

            if skippedDepth > 0 {
                if tag.isClosing { skippedDepth -= 1 }
                else if !tag.isSelfClosing { skippedDepth += 1 }
                continue
            }
            guard svgTags.contains(tag.name) else {
                if !tag.isClosing, !tag.isSelfClosing { skippedDepth = 1 }
                continue
            }
            if tag.name == "svg" {
                if tag.isClosing {
                    guard rootSeen, !rootClosed else { return nil }
                } else {
                    guard !rootSeen, stack.isEmpty else { return nil }
                    rootSeen = true
                }
            } else if !tag.isClosing {
                guard rootSeen, !rootClosed, !stack.isEmpty else { return nil }
            }

            if tag.isClosing {
                guard stack.last == tag.name else { return nil }
                stack.removeLast()
                result += "</\(tag.name)>"
                if stack.isEmpty { rootClosed = true }
            } else {
                result += "<\(tag.name)"
                for (name, value) in tag.attributes {
                    guard svgAttributes.contains(name),
                          let value = safeSVGAttribute(name, value)
                    else { continue }
                    result += " \(name)=\"\(escapedAttribute(value))\""
                }
                if tag.isSelfClosing {
                    result += "/>"
                    if tag.name == "svg" { rootClosed = true }
                } else {
                    result += ">"
                    stack.append(tag.name)
                }
            }
        }
        guard rootSeen, rootClosed, stack.isEmpty, skippedDepth == 0 else { return nil }
        return result
    }

    private static func svgTag(_ token: Substring) -> SVGTag? {
        var rest = token.drop(while: \.isWhitespace)
        let isClosing = rest.first == "/"
        if isClosing { rest = rest.dropFirst() }
        let name = rest.prefix(while: { $0.isLetter || $0.isNumber || "-_:".contains($0) })
        guard !name.isEmpty, name.allSatisfy(\.isASCII) else { return nil }
        rest = rest.dropFirst(name.count).drop(while: \.isWhitespace)
        if isClosing {
            guard rest.isEmpty else { return nil }
            return SVGTag(name: String(name), isClosing: true, isSelfClosing: false, attributes: [])
        }

        var attributes: [(String, String)] = [], seen: Set<String> = [], isSelfClosing = false
        while !rest.isEmpty {
            if rest.first == "/" {
                rest = rest.dropFirst().drop(while: \.isWhitespace)
                guard rest.isEmpty else { return nil }
                isSelfClosing = true
                break
            }
            let attribute = rest.prefix(while: { $0.isLetter || $0.isNumber || "-_:".contains($0) })
            guard !attribute.isEmpty, attribute.allSatisfy(\.isASCII) else { return nil }
            let key = String(attribute)
            guard seen.insert(key).inserted else { return nil }
            rest = rest.dropFirst(attribute.count).drop(while: \.isWhitespace)
            guard rest.first == "=" else { return nil }
            rest = rest.dropFirst().drop(while: \.isWhitespace)
            guard let quote = rest.first, quote == "\"" || quote == "'" else { return nil }
            rest = rest.dropFirst()
            guard let end = rest.firstIndex(of: quote) else { return nil }
            attributes.append((key, String(rest[..<end])))
            rest = rest[rest.index(after: end)...].drop(while: \.isWhitespace)
        }
        return SVGTag(name: String(name), isClosing: false, isSelfClosing: isSelfClosing, attributes: attributes)
    }

    private static func safeSVGAttribute(_ name: String, _ value: String) -> String? {
        switch name {
        case "xmlns":
            return value == "http://www.w3.org/2000/svg" ? value : nil
        case "fill", "stroke", "stop-color":
            return safePaint(value) ? value : nil
        case "clip-path", "marker-start", "marker-mid", "marker-end":
            return value == "none" || value.wholeMatch(of: /url\(#[A-Za-z_][A-Za-z0-9_.-]*\)/) != nil ? value : nil
        case "viewBox":
            return svgNumbers(value, count: 4) ? value : nil
        case "points":
            return svgNumbers(value, minimum: 4, even: true) ? value : nil
        case "d":
            let commands = "MmLlHhVvCcSsQqTtAaZz"
            return value.allSatisfy { $0.isNumber || $0.isWhitespace || commands.contains($0) || "+-.,eE".contains($0) } ? value : nil
        case "transform", "gradientTransform":
            return value.wholeMatch(of: /(?:\s*(?:matrix|translate|scale|rotate|skewX|skewY)\(\s*[-+0-9.eE,\s]+\)\s*)+/) == nil ? nil : value
        case "width", "height", "offset", "markerWidth", "markerHeight", "refX", "refY":
            return svgNumbers(value, count: 1, percent: true) ? value : nil
        case "x", "y", "cx", "cy", "r", "rx", "ry", "x1", "y1", "x2", "y2",
             "stroke-width", "opacity", "fill-opacity", "stroke-opacity", "stop-opacity", "font-size":
            return svgNumbers(value, count: 1) ? value : nil
        case "stroke-linecap":
            return ["butt", "round", "square"].contains(value) ? value : nil
        case "stroke-linejoin":
            return ["miter", "round", "bevel"].contains(value) ? value : nil
        case "fill-rule", "clip-rule":
            return ["nonzero", "evenodd"].contains(value) ? value : nil
        case "gradientUnits", "clipPathUnits":
            return ["userSpaceOnUse", "objectBoundingBox"].contains(value) ? value : nil
        case "markerUnits":
            return ["userSpaceOnUse", "strokeWidth"].contains(value) ? value : nil
        case "orient":
            return ["auto", "auto-start-reverse"].contains(value) || svgNumbers(value, count: 1) ? value : nil
        case "font-weight":
            return ["normal", "bold", "100", "200", "300", "400", "500", "600", "700", "800", "900"].contains(value) ? value : nil
        case "font-family":
            return value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || " ,_-".contains($0)) } ? value : nil
        case "text-anchor":
            return ["start", "middle", "end"].contains(value) ? value : nil
        case "id":
            return value.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_.-]*/) == nil ? nil : value
        default:
            return nil
        }
    }

    private static func safePaint(_ value: String) -> Bool {
        if value.wholeMatch(of: /url\(#[-A-Za-z0-9_.]+\)/) != nil { return true }
        let color = value.lowercased()
        if color.first == "#" {
            let digits = color.dropFirst()
            return [3, 4, 6, 8].contains(digits.count) && digits.allSatisfy { $0.isNumber || "abcdef".contains($0) }
        }
        return [
            "none", "transparent", "currentcolor", "black", "white", "gray", "grey", "silver", "red", "maroon",
            "orange", "yellow", "olive", "lime", "green", "teal", "aqua", "cyan", "blue", "navy", "purple", "fuchsia",
            "magenta", "rebeccapurple", "pink", "brown",
        ].contains(color)
    }

    private static func svgNumbers(_ value: String, count: Int? = nil, minimum: Int? = nil, even: Bool = false, percent: Bool = false) -> Bool {
        let values = value.split(whereSeparator: { $0.isWhitespace || $0 == "," })
        guard !values.isEmpty,
              count.map({ values.count == $0 }) ?? true,
              minimum.map({ values.count >= $0 }) ?? true,
              !even || values.count.isMultiple(of: 2)
        else { return false }
        return values.allSatisfy { part in
            let number = percent && part.last == "%" ? part.dropLast() : part[...]
            return Double(number).map(\.isFinite) == true
        }
    }

    private static func escapedAttribute(_ value: String) -> String {
        escaped(value).replacing("\"", with: "&quot;").replacing("'", with: "&#39;")
    }

    private static func tableCells(_ row: String) -> [String] {
        var cells = row.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        if cells.first == "" { cells.removeFirst() }
        if cells.last == "" { cells.removeLast() }
        return cells
    }

    private static func coloredText(_ text: String) -> String? {
        let matches = Array(text.matches(of: /(?i)<span\s+style="color:\s*(#[0-9a-f]{3}|#[0-9a-f]{4}|#[0-9a-f]{6}|#[0-9a-f]{8}|red|blue|green|black|white|gray|grey|orange|yellow|purple|pink|brown|teal|navy|cyan|magenta|fuchsia|lime|olive|silver|maroon|rebeccapurple)\s*">([^<]*)<\/span>/))
        guard !matches.isEmpty else { return nil }
        var result = "", cursor = text.startIndex
        for match in matches {
            result += escaped(String(text[cursor..<match.range.lowerBound]))
            result += "<span style=\"color:\(match.output.1)\">\(escaped(String(match.output.2)))</span>"
            cursor = match.range.upperBound
        }
        result += escaped(String(text[cursor...]))
        return result
    }
}
