import AnkiKit
@testable import AnkiServices
import Testing

/// A deck can have limits of its own. Editing them must reach the deck, and
/// must leave the preset it shares with other decks alone.
@Suite struct DeckLimitsTests {
    private func preset(new: Int, retention: Float) -> DeckConfig {
        DeckConfig(id: DeckConfigID(7), name: "Shared", config: .init(
            newPerDay: new, reviewsPerDay: 200, desiredRetention: retention
        ))
    }

    private func context(limits: DeckConfigsForUpdate.CurrentDeck.Limits?) -> DeckConfigsForUpdate {
        DeckConfigsForUpdate(
            allConfig: [.init(config: preset(new: 20, retention: 0.9))],
            currentDeck: .init(name: "Deck", configID: DeckConfigID(7), limits: limits)
        )
    }

    @Test func ownLimitsGoToTheDeck() {
        let (saved, limits) = splittingDeckLimits(
            of: preset(new: 5, retention: 0.85),
            in: context(limits: .init(new: 10, desiredRetention: 0.8))
        )
        #expect(limits?.new == 5)
        #expect(limits?.desiredRetention == 0.85)
        #expect(limits?.review == nil)
        #expect(saved.config.newPerDay == 20)
        #expect(saved.config.desiredRetention == 0.9)
    }

    @Test func withoutOwnLimitsThePresetChanges() {
        let (saved, limits) = splittingDeckLimits(of: preset(new: 5, retention: 0.85), in: context(limits: nil))
        #expect(limits == nil)
        #expect(saved.config.newPerDay == 5)
    }
}
