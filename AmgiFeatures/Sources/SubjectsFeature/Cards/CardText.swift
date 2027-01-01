//
//  CardText.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// One side of a new card: a picture, typed text, or both.
struct CardSide: Equatable, Sendable {
    var text = ""
    var picture: Data?
    /// A safe rich rendering made by the Markdown answer parser.
    var richHTML: String? = nil

    var isEmpty: Bool {
        picture == nil && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Turns what someone typed into the HTML of a card.
enum CardText {
    /// Typed text is never read as HTML. Formulas between `\(` and `\)` stay
    /// as they are, apart from the signs that HTML needs escaped.
    static func html(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "<br>")
    }

    static func hasFormula(_ text: String) -> Bool {
        text.firstRange(of: /\\\(.+?\\\)|(?s)\\\[.+?\\\]/) != nil
    }

    /// Enough for text that is drawn like a card. What is longer scrolls.
    static func height(of text: String) -> CGFloat {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false)
        let rows = lines.reduce(0) { $0 + max(1, ($1.count + 74) / 75) }
        // A formula on its own line is taller, and so is one with a fraction.
        let tall = text.ranges(of: "\\[").count + text.ranges(of: "\\frac").count
        return min(max(CGFloat(rows) * 27 + CGFloat(tall) * 30 + 44, 96), 340)
    }

    /// The picture comes first, then the text.
    static func field(text: String, pictureName: String?, richHTML: String? = nil) -> String {
        let image = pictureName.map { "<img src=\"\($0)\">" }
        let typed = richHTML ?? html(text)
        return [image, typed.isEmpty ? nil : typed].compactMap { $0 }.joined(separator: "<br>")
    }

    static func newPictureName() -> String { "amgi-\(UUID().uuidString.lowercased()).png" }

    /// The note type for a card with a question and an answer: "Basic", or
    /// else another one with two fields. Never a cloze type, which also has
    /// two fields but makes no card without a gap.
    static func rank(name: String, fieldCount: Int) -> Int? {
        guard fieldCount == 2, !name.localizedCaseInsensitiveContains("cloze") else { return nil }
        if name == "Basic" { return 0 }
        return name.hasPrefix("Basic") ? 1 : 2
    }
}
