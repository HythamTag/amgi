//
//  NoteFieldText.swift
//  BrowseFeature
//

import Foundation

/// Converts between a field's stored HTML and plain text, for the fields where
/// that loses nothing.
enum NoteFieldText {
    private static let lineBreak = #"<br\s*/?>"#

    /// Whether the field holds only text and line breaks. MathJax written as
    /// `\\( … \\)` is text.
    static func isPlain(_ html: String) -> Bool {
        // A bare newline is only a space on the card, but would be saved as a break.
        guard !html.contains("\n") else { return false }
        let body = html.replacingOccurrences(
            of: lineBreak, with: "", options: [.regularExpression, .caseInsensitive]
        )
        if body.range(of: #"<[a-zA-Z/!]"#, options: .regularExpression) != nil { return false }
        // An entity we would not write back the same way.
        return Self.html(fromText: text(fromHTML: body)) == canonical(body)
    }

    static func text(fromHTML html: String) -> String {
        html
            .replacingOccurrences(of: lineBreak, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "&nbsp;", with: "\u{a0}")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    static func html(fromText text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\u{a0}", with: "&nbsp;")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    /// One spelling for characters that may be stored bare or as an entity.
    private static func canonical(_ html: String) -> String {
        html
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "\u{a0}", with: "&nbsp;")
            .replacingOccurrences(of: #"&(?![a-zA-Z#][a-zA-Z0-9]*;)"#, with: "&amp;", options: .regularExpression)
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
