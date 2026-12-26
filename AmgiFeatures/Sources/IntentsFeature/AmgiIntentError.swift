//
//  AmgiIntentError.swift
//  IntentsFeature
//
//  Created by Vladimir Gusev on 19.09.2026.
//

import AppIntents
import Foundation

enum AmgiIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noSnapshot
    case badDeckId
    case syncFailed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noSnapshot:
            "Open Amgi once, then try again."
        case .badDeckId:
            "This deck is gone."
        case .syncFailed(let message):
            "Syncing did not work: \(message)"
        }
    }
}
