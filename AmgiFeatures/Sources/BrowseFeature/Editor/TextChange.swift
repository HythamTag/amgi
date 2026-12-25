//
//  TextChange.swift
//  BrowseFeature
//

import Foundation

/// Marks what is different between two versions of a field, word by word.
enum TextChange {
    static let removedClass = "amgi-removed"
    static let addedClass = "amgi-added"

    /// The two versions with their differences marked. Without the marks they
    /// are the same as before.
    static func marked(old: String, new: String) -> (old: String, new: String) {
        guard old != new else { return (old, new) }
        let before = pieces(of: old), after = pieces(of: new)
        // Comparing takes time with the square of the length.
        guard before.count + after.count <= 12_000 else { return (old, new) }
        var removed: Set<Int> = [], added: Set<Int> = []
        for change in after.map(\.text).difference(from: before.map(\.text)) {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        return (mark(before, removed, removedClass), mark(after, added, addedClass))
    }

    struct Piece: Equatable {
        enum Kind { case word, space, whole, hidden }

        let text: Substring
        let kind: Kind
    }

    /// Cuts a field into words, spaces, things that only change as a whole,
    /// such as a formula or a picture, and code that nobody sees.
    static func pieces(of html: String) -> [Piece] {
        let whole = /(?s)\\\(.*?\\\)|\\\[.*?\\\]|\[sound:[^\]]*\]|(?i:<img\b[^>]*>|<svg\b.*?<\/svg>)|&[#A-Za-z0-9]{1,32};/
        // Tags, and the signs of a gap text.
        let hidden = /(?s)(?i:<!--.*?-->|<(style|script)\b.*?<\/\1>)|<[^>]*>|\{\{c[0-9,]+::|::|\}\}/
        var pieces: [Piece] = []
        var rest = html[...]
        while let first = rest.first {
            let text: Substring
            let kind: Piece.Kind
            if let match = rest.prefixMatch(of: whole) {
                (text, kind) = (match.output, .whole)
            } else if let match = rest.prefixMatch(of: hidden) {
                (text, kind) = (match.output.0, .hidden)
            } else if first.isWhitespace {
                (text, kind) = (rest.prefix(while: \.isWhitespace), .space)
            } else if first.isLetter || first.isNumber {
                (text, kind) = (rest.prefix { $0.isLetter || $0.isNumber }, .word)
            } else {
                (text, kind) = (rest.prefix(1), .word)
            }
            pieces.append(Piece(text: text, kind: kind))
            rest = rest[text.endIndex...]
        }
        return pieces
    }

    private static func mark(_ pieces: [Piece], _ changed: Set<Int>, _ name: String) -> String {
        var result = ""
        var index = 0
        while index < pieces.count {
            guard changed.contains(index), pieces[index].kind == .word || pieces[index].kind == .whole else {
                result += pieces[index].text
                index += 1
                continue
            }
            // A space between two changed words belongs to them. A space alone
            // is not marked: it can stand between the cells of a table, where
            // nothing may be added.
            var end = index
            while end < pieces.count, pieces[end].kind != .hidden, changed.contains(end) || pieces[end].kind == .space { end += 1 }
            var run = pieces[index..<end]
            var space: Substring = ""
            if let last = run.last, last.kind == .space {
                space = last.text
                run.removeLast()
            }
            result += "<mark class=\"\(name)\">\(run.map(\.text).joined())</mark>\(space)"
            index = end
        }
        return result
    }
}
