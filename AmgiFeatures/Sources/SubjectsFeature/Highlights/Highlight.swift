//
//  Highlight.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme
import UIKit

enum HighlightTint: String, Codable, CaseIterable, Sendable {
    case yellow, green, pink, blue

    var name: String {
        switch self {
        case .yellow: L("Yellow")
        case .green: L("Green")
        case .pink: L("Pink")
        case .blue: L("Blue")
        }
    }

    var color: UIColor {
        switch self {
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .pink: .systemPink
        case .blue: .systemBlue
        }
    }
}

/// Words or a piece of a slide in a colour. The document itself stays as it
/// is: the colour is drawn over it.
struct Highlight: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    /// Counted from zero.
    let page: Int
    /// One for every line, in the coordinates of `PaperLayout`.
    let rects: [CGRect]
    var tint: HighlightTint
    /// Empty for a formula or a picture.
    let text: String
    let created: Date

    var rect: CGRect { rects.reduce(CGRect.null) { $0.union($1) } }
}

/// What is worth finding again in a document.
struct Mark: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable, CaseIterable {
        case highlight, derivation, cover

        var title: String {
            switch self {
            case .highlight: L("Highlights")
            case .derivation: L("Derivations")
            case .cover: L("Covered")
            }
        }

        var symbol: String {
            switch self {
            case .highlight: "highlighter"
            case .derivation: "function"
            case .cover: "eye.slash"
            }
        }
    }

    let id: UUID
    let kind: Kind
    let page: Int
    let rect: CGRect
    /// Empty when only its picture says what it is.
    var title = ""
    var tint: HighlightTint?
    /// "3a" for an own page in a PDF.
    var ownPage: String?

    var pageName: String { ownPage ?? "\(page + 1)" }
}

extension WritingIndex {
    /// In reading order.
    var marks: [Mark] {
        let all = highlights.map { Mark(id: $0.id, kind: .highlight, page: $0.page, rect: $0.rect, title: $0.text, tint: $0.tint) }
            + derivations.map { Mark(id: $0.id, kind: .derivation, page: $0.page, rect: $0.rect, title: $0.title) }
            + covers.map { Mark(id: $0.id, kind: .cover, page: $0.page, rect: $0.rect) }
        let names = ownNames
        return all.map { mark in
            var mark = mark
            mark.ownPage = names[mark.page]
            return mark
        }
        .sorted {
            let first = place(of: $0.page), second = place(of: $1.page)
            return first == second ? ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) : first < second
        }
    }
}
