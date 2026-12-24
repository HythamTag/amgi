//
//  DeckDetailDestination.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import Foundation
import Theme
import AnkiKit
import CasePaths

/// Single source of truth for every modal axis on the deck-detail screen:
/// full-screen review, sheets, and alerts. (There was a fourth, `importer`,
/// until import was consolidated into the Library toolbar on 2026-09-18.)
@CasePathable
enum DeckDetailDestination {
    /// Studies this deck, or the session deck Custom Study made.
    case review(DeckID)
    case alert(DeckDetailAlert)
    case sheet(DeckDetailSheet)
}

@CasePathable
enum DeckDetailSheet: Identifiable {
    case addNote
    case showDeckOptions
    case exportFile(URL)
    case createSubdeck
    case customStudy

    var id: String {
        switch self {
        case .addNote: "addNote"
        case .showDeckOptions: "showDeckOptions"
        case .exportFile(let url): "exportFile-\(url.absoluteString)"
        case .createSubdeck: "createSubdeck"
        case .customStudy: "customStudy"
        }
    }
}

@CasePathable
enum DeckDetailAlert {
    case empty
    case error(title: String, message: String)
}
