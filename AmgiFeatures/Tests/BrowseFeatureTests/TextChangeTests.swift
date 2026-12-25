//
//  TextChangeTests.swift
//  BrowseFeatureTests
//

import Testing
@testable import BrowseFeature

struct TextChangeTests {
    /// Removed text in [-…-], added text in [+…+].
    private func changes(_ old: String, _ new: String) -> [String] {
        let marked = TextChange.marked(old: old, new: new)
        return [marked.old, marked.new].map {
            $0.replacing("<mark class=\"amgi-removed\">", with: "[-").replacing("<mark class=\"amgi-added\">", with: "[+")
                .replacing("</mark>", with: "|]")
        }
    }

    @Test func onlyTheChangedWordsAreMarked() {
        #expect(changes("one two three", "one 2 three") == ["one [-two|] three", "one [+2|] three"])
        #expect(changes("one", "one") == ["one", "one"])
        #expect(changes("a b", "a b c d") == ["a b", "a b [+c d|]"])
    }

    @Test func aFormulaChangesAsAWhole() {
        #expect(changes("so \\(x^2 + 1\\) it", "so \\(x^2 + 2\\) it") == ["so [-\\(x^2 + 1\\)|] it", "so [+\\(x^2 + 2\\)|] it"])
        #expect(changes("a <img src=\"1.png\">", "a <img src=\"2.png\">")
            == ["a [-<img src=\"1.png\">|]", "a [+<img src=\"2.png\">|]"])
        #expect(changes("a &lt; b", "a &gt; b") == ["a [-&lt;|] b", "a [+&gt;|] b"])
    }

    @Test func tagsStayOutsideOfTheMarks() {
        #expect(changes("<p>one</p>", "<p>one</p><p>two <b>three</b></p>")[1] == "<p>one</p><p>[+two|] <b>[+three|]</b></p>")
        #expect(changes("", "<table>\n<tr> <td>x</td>\n</tr></table>")[1] == "<table>\n<tr> <td>[+x|]</td>\n</tr></table>")
        #expect(changes("<style>a{}</style>x", "<style>b{}</style>x") == ["<style>a{}</style>x", "<style>b{}</style>x"])
        #expect(changes("{{c1::Rome::city}}", "{{c1::Paris::city}}")[1] == "{{c1::[+Paris|]::city}}")
    }
}
