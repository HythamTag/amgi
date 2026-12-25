//
//  CardFaceTests.swift
//  AppSharedTests
//

import AnkiKit
import Testing
@testable import AppShared

struct CardFaceTests {
    @Test func anAnswerWithItsQuestionIsUsedAsItIs() {
        let back = "<style>.a{}</style>What <b>is</b> it?<hr id=answer>That"
        let card = RenderedCard(frontHTML: "<style>.a{}</style>What is <i>it?</i> [sound:a.mp3]", backHTML: back, cardCSS: "")
        #expect(CardFace.whole(card) == back)
    }

    @Test func aMissingQuestionIsPutOnTop() {
        let card = RenderedCard(frontHTML: "What?", backHTML: "That", cardCSS: "")
        #expect(CardFace.whole(card) == "What?<hr id=answer>That")
    }
}
