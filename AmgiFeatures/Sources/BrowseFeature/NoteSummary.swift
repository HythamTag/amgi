//
//  NoteSummary.swift
//  BrowseFeature
//

package import AnkiKit
import AppCore
import Foundation
import Theme

/// What a list row shows of a note: readable text instead of the stored HTML.
package struct NoteSummary: Hashable {
    let title: String
    let isMarked: Bool

    init(_ note: NoteRecord) {
        title = Self.words(of: note) ?? L("Picture or Sound Only")
        isMarked = NoteMark.isMarked(tags: note.tags)
    }

    /// The first words of a card, which are its question. `nil` when it has
    /// only pictures or sounds.
    package static func words(of note: NoteRecord) -> String? {
        let fields = note.flds.split(separator: "\u{1f}", omittingEmptySubsequences: false)
        guard let first = fields.firstIndex(where: { !line(String($0)).isEmpty }) else { return nil }
        return line(String(fields[CardText.questionField(of: fields, first: first)]))
    }

    /// The start of a field on one line. Long fields are cut first: a row
    /// shows a few words, and a field can hold pages of HTML.
    static func line(_ html: String) -> String { CardText.line(html) }
}
