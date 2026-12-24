//
//  NoteSummary.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import Foundation
import Theme

/// What a list row shows of a note: readable text instead of the stored HTML.
struct NoteSummary: Hashable {
    let title: String
    let subtitle: String?
    let isMarked: Bool

    init(_ note: NoteRecord, notetypeName: String?) {
        let fields = note.flds.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
        let texts = fields.map(Self.line)
        title = texts.first { !$0.isEmpty } ?? L("Picture or Sound Only")
        subtitle = texts.drop { $0.isEmpty }.dropFirst().first { !$0.isEmpty }
            ?? composeNoteSubtitle(notetypeName: notetypeName, tags: note.tags)
        isMarked = NoteMark.isMarked(tags: note.tags)
    }

    /// The start of a field on one line. Long fields are cut first: a row
    /// shows a few words, and a field can hold pages of HTML.
    static func line(_ html: String) -> String {
        var text = CardText.plainText(
            String(html.prefix(4000))
                .replacing(/<br\s*\/?>|<\/(div|p|li|tr|h[1-6])>/.ignoresCase(), with: " ")
        )
        text = text.replacing(/\{\{c\d+::(.*?)(::[^}]*)?\}\}/) { $0.output.1 }
        return String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(300))
    }
}
