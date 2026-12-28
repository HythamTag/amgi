//
//  CardTextTests.swift
//  AnkiKitTests
//
//  Created by Vladimir Gusev on 20.08.2026.
//

import Testing
@testable import AnkiKit

/// `CardText` replaced four mutually inequivalent HTML strippers and three
/// spellings of the `[sound:]` pattern, so these pin the behaviour the
/// surfaces now share.
@Suite("Card text parsing")
struct CardTextTests {
    @Test("strips tags and audio markers")
    func stripsTagsAndMarkers() {
        let html = "<div>Hello <b>world</b></div>[sound:a.mp3]"
        #expect(CardText.plainText(html) == "Hello world")
    }

    @Test("a label in front is not the question")
    func labelIsNotTheQuestion() {
        let labelled = ["04_Event_Perception", "Definition", "def", "What does an event camera measure?", "Changes of brightness"]
        #expect(CardText.questionField(of: labelled, first: 0) == 3)
        let asked = ["01_Signals", "Comparison", "compare", "Compare the four kinds of devices for this", "The first one is"]
        #expect(CardText.questionField(of: asked, first: 0) == 3)
        // The name of a function can be all there is to ask.
        #expect(CardText.questionField(of: ["torch.no_grad", "Turns off the gradient in the whole block"], first: 0) == 0)
        #expect(CardText.questionField(of: ["der_Hund", "dog", "", ""], first: 0) == 0)
        #expect(CardText.questionField(of: ["What is a word?", "a", "b", "This one is longer than the others"], first: 0) == 0)
    }

    @Test("removes style block contents, not just the tags")
    func stripsStyleBlockContents() {
        // Only the watch's stripper did this, so the same note rendered
        // differently there than in the native iOS renderer.
        let html = "<style>.card { color: red; }</style>Front"
        #expect(CardText.plainText(html) == "Front")
    }

    @Test("removes script block contents")
    func stripsScriptBlockContents() {
        let html = "<script>var x = 1;</script>Front"
        #expect(CardText.plainText(html) == "Front")
    }

    @Test("decodes the entities notes actually carry")
    func decodesEntities() {
        #expect(CardText.plainText("a &amp; b &lt;c&gt;") == "a & b <c>")
    }

    @Test("decodes ampersand last so entities aren't double-decoded")
    func ampersandDecodedLast() {
        // "&amp;lt;" should become "&lt;" — literal text — not "<".
        #expect(CardText.plainText("&amp;lt;") == "&lt;")
    }

    @Test("collapses blank runs")
    func collapsesBlankRuns() {
        #expect(CardText.plainText("a<br><br><br>b").contains("a"))
        #expect(!CardText.plainText("a\n\n\nb").contains("\n\n"))
    }

    @Test("extracts sound filenames in order")
    func extractsSoundFilenames() {
        let html = "[sound:one.mp3] middle [sound:two.ogg]"
        #expect(CardText.soundFilenames(in: html) == ["one.mp3", "two.ogg"])
    }

    @Test("sound marker is case-insensitive")
    func soundMarkerIsCaseInsensitive() {
        // Real collections contain [Sound:...]; three of the four previous
        // copies of this pattern missed those.
        #expect(CardText.soundFilenames(in: "[Sound:x.mp3]") == ["x.mp3"])
    }

    @Test("TTS text turns block tags into spaces")
    func ttsBreaksBecomeSpaces() {
        #expect(CardText.plainTextForTTS("猫<br>犬") == "猫 犬")
        #expect(CardText.plainTextForTTS("猫<br/>犬") == "猫 犬")
        #expect(CardText.plainTextForTTS("Hello<div>world</div>") == "Hello world")
        #expect(CardText.plainTextForTTS("a<b>b</b>c") == "abc")
    }

    @Test("TTS text decodes named and numeric entities")
    func ttsDecodesEntities() {
        #expect(CardText.plainTextForTTS("wait&hellip;") == "wait\u{2026}")
        #expect(CardText.plainTextForTTS("it&#x27;s &#39;ok&#39; &amp;lt;") == "it's 'ok' &lt;")
        #expect(CardText.plainTextForTTS("a&nbsp;b &unknown; c") == "a b &unknown; c")
        #expect(CardText.plainTextForTTS("caf&eacute; &uuml;ber &ntilde; &yuml;") == "caf\u{E9} \u{FC}ber \u{F1} \u{FF}")
        #expect(CardText.plainTextForTTS("a&#1;b&#9;c") == "a&#1;b\tc")
        #expect(CardText.plainTextForTTS("a&#127;b&#x85;c&#x9F;d&#xA0;e") == "a&#127;b&#x85;c&#x9F;d e")
    }

    @Test("formulas come without tags, entities and gaps")
    func formulasOfACard() {
        let html = #"The <b>rule</b> \(a &lt; b\) and<br>\[ {{c1::\frac{a}{b}}} = {{c2::x::hint}} \] [$]y[/$] [$$]z^2[/$$] <anki-mathjax block="true">q</anki-mathjax>"#
        #expect(CardText.formulas(in: html) == ["a < b", #"\frac{a}{b} = x"#, "y", "z^2", "q"])
        #expect(CardText.formulas(in: "nothing (here) [at all]").isEmpty)
    }

    @Test("words come without tags and formulas")
    func wordsOfACard() {
        let html = "The <b>Jacobian</b><br>end-effector \u{1f}of a robot \\(\\theta_{max}\\) robot"
        #expect(CardText.words(in: html) == ["Jacobian", "end-effector", "robot"])
    }

    @Test("no markers yields no filenames")
    func noMarkers() {
        #expect(CardText.soundFilenames(in: "plain text").isEmpty)
    }

    @Test func aLineIsForTheEye() {
        #expect(CardText.line(#"<p class="rl-source"><b>L05-U-078</b></p><p>Write \(r_{t+1} < 2\).</p><p>Why?</p>"#) == "Write rₜ₊₁ < 2. Why?")
        #expect(CardText.line(#"<p class="source">Only this</p>"#) == "Only this")
        #expect(CardText.line(#"Is {{c1::\(\frac{a}{b}\)::hint}} &lt; 1?"#) == "Is a/b < 1?")
    }

    @Test(arguments: [
        (#"r_{t+1} + \gamma \max_{a} Q(s', a)"#, "rₜ₊₁ + γ maxₐ Q(s′, a)"),
        (#"\nabla_\theta J(\theta) = \mathbb{E}\left[G_t\right]"#, "∇_θ J(θ) = 𝔼[Gₜ]"),
        (#"\frac{a+b}{2} \le \sqrt{x^2+y^2}"#, "(a+b)/2 ≤ √(x²+y²)"),
        (#"J^\top J, x^{*}, \hat{x}^2"#, "Jᵀ J, x*, x\u{302}²"),
        (#"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"#, "[a b ; c d]"),
        (#"\frac"#, "/"), ("^", ""), ("{{", ""), (#"a\"#, "a"),
    ])
    func formulasInPlainLetters(tex: String, words: String) {
        #expect(FormulaText.plain(tex) == words)
    }
}
