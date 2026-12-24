//
//  NoteFieldTextTests.swift
//  BrowseFeatureTests
//

import Testing
@testable import BrowseFeature

/// Editing a field used to strip its tags, so opening and saving a card with a
/// picture or a table deleted it.
@Suite("Note field text")
struct NoteFieldTextTests {
    @Test(arguments: [
        "", "hello", "one<br>two", "a &amp; b", "x &lt; y", "\\(a_1 &lt; b\\)", "say \"hi\"", "a&nbsp;b",
    ])
    func plainFieldsComeBackUnchanged(_ html: String) {
        #expect(NoteFieldText.isPlain(html))
        #expect(NoteFieldText.html(fromText: NoteFieldText.text(fromHTML: html)) == html)
    }

    @Test(arguments: [
        "<img src=\"a.png\">", "<b>bold</b>", "text<table><tr><td>1</td></tr></table>", "<ul><li>a</li></ul>",
        "<div>line</div>", "caf&eacute;", "first\nsecond", "<!-- note -->",
    ])
    func markupIsNeverTreatedAsPlainText(_ html: String) {
        #expect(!NoteFieldText.isPlain(html))
    }

    @Test func lineBreaksAreShownAndSaved() {
        #expect(NoteFieldText.text(fromHTML: "one<br/>two<BR>three") == "one\ntwo\nthree")
        #expect(NoteFieldText.html(fromText: "one\ntwo") == "one<br>two")
    }

    @Test func typedSymbolsAreEscaped() {
        #expect(NoteFieldText.html(fromText: "a < b & c") == "a &lt; b &amp; c")
    }
}
