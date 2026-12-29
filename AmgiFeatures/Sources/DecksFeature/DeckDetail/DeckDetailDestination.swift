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
/// sheets and alerts. Studying is not one of them: the app's root opens it for
/// every screen, through `LibraryActions.study`.
@CasePathable
enum DeckDetailDestination {
    case alert(DeckDetailAlert)
    case sheet(DeckDetailSheet)
}

@CasePathable
enum DeckDetailSheet: Identifiable {
    case addNote
    case exportFile(URL)
    case createSubdeck
    case choice
    case reset

    var id: String {
        switch self {
        case .addNote: "addNote"
        case .exportFile(let url): "exportFile-\(url.absoluteString)"
        case .createSubdeck: "createSubdeck"
        case .choice: "choice"
        case .reset: "reset"
        }
    }
}

@CasePathable
enum DeckDetailAlert {
    case empty
    case error(title: String, message: String)
}
