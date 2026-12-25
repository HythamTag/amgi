//
//  AnswerSteps.swift
//  ReviewCore
//

import Foundation

/// Cuts an answer into the steps it is written in: paragraphs, lines and the
/// points of a list. The first ones make hints.
enum AnswerSteps {
    private struct Node {
        /// Empty for words between two blocks.
        var name = ""
        var open = ""
        var inside = ""
        var close = ""

        var html: String { open + inside + close }
    }

    /// Nothing when the card does not say where its answer starts.
    static func steps(ofBack html: String) -> [String] {
        guard let line = html.range(of: #"<hr\b[^>]*\bid\s*=\s*["']?answer\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) else { return [] }
        let answer = html[line.upperBound...]
            .replacing(/(?is)<(style|script)\b.*?<\/\1\s*>|<!--.*?-->|\[sound:[^\]]*\]|\[anki:tts.*?\[\/anki:tts\]/, with: "")
        return joined(split(String(answer), depth: 0))
    }

    /// What someone would read, to see whether there is anything.
    static func words(_ html: String) -> String {
        html.replacing(/<[^>]*>/, with: " ").replacing("&nbsp;", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "center", "details", "div", "dl", "figure", "footer", "h1", "h2", "h3", "h4", "h5", "h6",
        "header", "li", "main", "ol", "p", "pre", "section", "table", "ul",
    ]
    private static let wrappers: Set<String> = ["article", "blockquote", "center", "div", "main", "section"]
    private static let void: Set<String> = ["area", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"]

    private static func split(_ html: String, depth: Int) -> [String] {
        let nodes = nodes(of: html).filter { !isEmpty($0.html) }
        // A lone box around everything keeps its look around every step.
        if nodes.count == 1, let only = nodes.first, depth < 6 {
            if wrappers.contains(only.name) { return split(only.inside, depth: depth + 1).map { only.open + $0 + only.close } }
        }
        return nodes.flatMap { node in
            guard node.name == "ul" || node.name == "ol" else { return [node.html] }
            let points = Self.nodes(of: node.inside).filter { !isEmpty($0.html) }
            guard points.count > 1, points.allSatisfy({ $0.name == "li" }) else { return [node.html] }
            return points.enumerated().map { place, point in
                (node.name == "ol" ? "<ol start=\"\(place + 1)\">" : node.open) + point.html + node.close
            }
        }
    }

    private static func isEmpty(_ html: String) -> Bool {
        !html.contains(/(?i)<(img|svg|video|canvas|table)\b/) && words(html).isEmpty
    }

    /// "It has three parts:" says nothing alone.
    private static func joined(_ steps: [String]) -> [String] {
        var result: [String] = [], open = false
        for step in steps {
            if open, let last = result.popLast() { result.append(last + step) } else { result.append(step) }
            open = words(step).hasSuffix(":") || step.contains(/(?i)^\s*<h[1-6]\b/)
        }
        return result
    }

    /// The blocks of the outermost level, and the lines between them.
    private static func nodes(of html: String) -> [Node] {
        var nodes: [Node] = [], line = Node(), block: Node?, level = 0, inline = 0
        func flush() {
            if !line.inside.isEmpty { nodes.append(line) }
            line = Node()
        }
        func add(_ text: Substring) {
            if block == nil { line.inside += text } else { block?.inside += text }
        }

        var place = html.startIndex
        // A formula stays whole, whatever is in it.
        for match in html.matches(of: /(?s)\\\(.*?\\\)|\\\[.*?\\\]|<anki-mathjax\b.*?<\/anki-mathjax>|<(\/?)([A-Za-z][A-Za-z0-9]*)\b[^>]*>/) {
            add(html[place..<match.range.lowerBound])
            place = match.range.upperBound
            guard let tag = match.output.2.map({ $0.lowercased() }) else {
                add(match.output.0)
                continue
            }
            let isEnd = match.output.1 == "/"
            if let open = block {
                if tag == open.name { level += isEnd ? -1 : 1 }
                if level == 0 {
                    block?.close = String(match.output.0)
                    if let block { nodes.append(block) }
                    block = nil
                } else {
                    add(match.output.0)
                }
            } else if tag == "br" || tag == "hr", inline == 0 {
                flush()
            } else if blocks.contains(tag), inline == 0 {
                flush()
                // An end without a start belongs to nothing.
                if !isEnd {
                    block = Node(name: tag, open: String(match.output.0))
                    level = 1
                }
            } else {
                if !void.contains(tag) { inline = max(0, inline + (isEnd ? -1 : 1)) }
                add(match.output.0)
            }
        }
        add(html[place...])
        // A block that is never closed ends with the card.
        if let block { nodes.append(block) }
        flush()
        return nodes
    }
}
