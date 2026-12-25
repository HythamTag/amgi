//
//  PieceTypes.swift
//  SubjectsFeature
//

import Foundation

/// A part of a slide that someone drew a loop around.
struct Piece: Identifiable, Hashable, Sendable {
    let id: UUID
    /// Counted from zero.
    let page: Int
    /// In the coordinates of `PaperLayout`.
    let rect: CGRect
    /// The printed words someone selected, and where their lines are.
    var text = ""
    var lines: [CGRect] = []
    /// It has a colour already.
    var highlight: UUID?

    init(id: UUID = UUID(), page: Int, rect: CGRect, text: String = "", lines: [CGRect] = [], highlight: UUID? = nil) {
        self.id = id
        self.page = page
        self.rect = rect
        self.text = text
        self.lines = lines
        self.highlight = highlight
    }
}

/// Hides a part of a slide while someone tests themselves.
struct Cover: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    /// Counted from zero.
    var page: Int
    let rect: CGRect
}

/// What a touch on a page does.
enum DocumentMode: String, CaseIterable, Identifiable, Sendable {
    case read, write, test

    var id: String { rawValue }
}
