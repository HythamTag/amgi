//
//  DueCountIntent.swift
//  IntentsFeature
//
//  Created by Vladimir Gusev on 19.09.2026.
//

import AppCore
public import AppIntents
import Foundation

public struct DueCountIntent: AppIntent {
    public init() {}

    public static let title: LocalizedStringResource = "How Many Cards Today?"
    public static let description = IntentDescription(
        "Says how many cards are waiting for you.",
        categoryName: "Cards"
    )
    public static let openAppWhenRun = false

    @Parameter(title: "Deck")
    public var deck: AmgiDeckEntity?

    public static var parameterSummary: some ParameterSummary {
        Summary("How many cards today in \(\.$deck)")
    }

    public func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let deckId = deck.map { $0.deckId ?? 0 } ?? 0
        guard let snapshot = WidgetSnapshotStore.read(deckId: deckId) else {
            throw AmgiIntentError.noSnapshot
        }
        let due = snapshot.totalDue
        return .result(
            value: due,
            dialog: due == 0
                ? "No cards today in \(snapshot.displayName)."
                : "^[\(due) card](inflect: true) today in \(snapshot.displayName)."
        )
    }
}
