//
//  NotebookKind.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// The three kinds of own paper in a folder.
enum NotebookKind: CaseIterable, Identifiable {
    /// Pages below each other.
    case pages
    /// One large free paper.
    case board
    /// A board with boxes that hang together.
    case map

    /// What someone can make. A map without boxes is as free as a board was,
    /// so boards that are there stay, and no new ones come.
    static let offered: [NotebookKind] = [.pages, .map]

    var id: Self { self }

    var symbol: String {
        switch self {
        case .pages: "book.closed"
        case .board: "scribble.variable"
        case .map: "point.3.connected.trianglepath.dotted"
        }
    }

    var picture: NewThing.Kind {
        switch self {
        case .pages: .notebook
        case .board: .board
        case .map: .map
        }
    }

    var newTitle: String {
        switch self {
        case .pages: L("New Notebook")
        case .board: L("New Board")
        case .map: L("New Map")
        }
    }

    /// In a menu: something opens before it is there.
    var newItem: String {
        switch self {
        case .pages: L("New Notebook…")
        case .board: L("New Board…")
        case .map: L("New Map…")
        }
    }

    var makeTitle: String {
        switch self {
        case .pages: L("Make Notebook")
        case .board: L("Make Board")
        case .map: L("Make Map")
        }
    }

    var colourTitle: String {
        switch self {
        case .pages: L("Cover and Colour")
        case .board: L("Colour of the Board")
        case .map: L("Colour of the Map")
        }
    }

    var colourItem: String {
        switch self {
        case .pages: L("Cover and Colour…")
        case .board: L("Colour of the Board…")
        case .map: L("Colour of the Map…")
        }
    }

    var about: String {
        switch self {
        case .pages: L("You can change the paper of every page later.")
        case .board: L("A board has no pages. It is one large free paper for ideas, drawings and pieces of slides.")
        case .map: L("One large free paper. Write and draw anywhere, or let boxes branch off from the one in the middle.")
        }
    }

    /// For one that nobody gave a name yet.
    func usualName(_ date: Date = .now) -> String {
        let day = date.formatted(.dateTime.day().month(.wide))
        return switch self {
        case .pages: L("Notebook, \(day)")
        case .board: L("Board, \(day)")
        case .map: L("Map, \(day)")
        }
    }

    var paper: Notebook {
        switch self {
        case .pages: .new()
        case .board: .board()
        case .map: .board(paper: .map)
        }
    }
}

extension SubjectFile {
    /// `nil` for a PDF.
    var kind: NotebookKind? { isMap ? .map : isBoard ? .board : isNotebook ? .pages : nil }
    var symbol: String { kind?.symbol ?? "doc.richtext" }
}

extension DocumentModel {
    /// Says whose cards they are.
    func cardsTitle(page: Int) -> String {
        if map != nil { return L("Cards of This Map") }
        return isBoard ? L("Cards of This Board") : L("Cards of Page \(index.name(of: page))")
    }
}
