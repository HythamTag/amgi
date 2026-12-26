//
//  DeckDetailViewTests.swift
//  AmgiAppTests
//
//  Created by Vladimir Gusev on 16.07.2026.
//

import Testing
import AnkiKit
@testable import AmgiApp
@testable import DecksFeature

/// The page is titled with the deck's own name, not with the path to it.
@Suite struct DeckDetailViewTests {
    @Test func topLevelDeckNameIsUnchanged() {
        #expect(DeckInfo.title(of: "Books") == "Books")
    }

    @Test func subdeckReturnsLeafSegmentOnly() {
        #expect(DeckInfo.title(of: "Languages::Korean") == "Korean")
    }

    @Test func subdeckLeafWithEmojiIsPreserved() {
        #expect(DeckInfo.title(of: "Languages::📚 Vocab") == "📚 Vocab")
    }

    @Test func deeplyNestedPathReturnsOnlyTheLeaf() {
        #expect(DeckInfo.title(of: "A::B::C::D") == "D")
    }

    @Test func aNameFromAFileIsReadable() {
        #expect(DeckInfo.title(of: "RIG::01_Social_Signal_Analysis") == "01 Social Signal Analysis")
        #expect(DeckInfo.title(of: "Value of x_t") == "Value of x_t")
        #expect(DeckInfo.title(of: "_") == "_")
        #expect(DeckInfo.path(of: "RIG Lectures::04_Event_Based::x") == "RIG Lectures › 04 Event Based › x")
    }
}

@MainActor
@Suite struct DeckDetailEmptinessTests {
    private let noneDue = DeckCounts.zero

    @Test func fullyReviewedDeckIsNotEmpty() {
        #expect(!DeckDetailModel.isEmpty(cardTotal: 42, counts: noneDue, childDecks: []))
    }

    @Test func deckWithNoCardsIsEmpty() {
        #expect(DeckDetailModel.isEmpty(cardTotal: 0, counts: noneDue, childDecks: []))
    }

    @Test func suspendedOnlyDeckIsNotEmpty() {
        // `includingInactive` counts suspended/buried cards, so a deck the
        // user suspended wholesale still has cards.
        #expect(!DeckDetailModel.isEmpty(cardTotal: 7, counts: noneDue, childDecks: []))
    }

    @Test func dueCountsStandInUntilTheCardTotalArrives() {
        let due = DeckCounts(newCount: 3, learnCount: 0, reviewCount: 0)
        #expect(!DeckDetailModel.isEmpty(cardTotal: nil, counts: due, childDecks: []))
        #expect(DeckDetailModel.isEmpty(cardTotal: nil, counts: noneDue, childDecks: []))
    }
}
