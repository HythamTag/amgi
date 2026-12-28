import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import Handwriting

/// The reader of iPadOS 27, beside the one for pictures.
@Suite("Words from the lines of the pencil", .serialized)
struct StrokeWordsTests {
    private func ink(_ text: String) -> [InkStroke] {
        Capitals.lines(text, at: CGPoint(x: 500, y: 900), height: 60).compactMap { InkStroke(points: $0) }
    }

    @Test func aLineIsAsLargeAsOnASheet() {
        let ink = ink("HEALTH MAN"), drawing = StrokeWords.drawing(of: ink)
        #expect(drawing.strokes.count == ink.count)
        #expect((drawing.bounds.height - StrokeWords.letter).magnitude < 6, "\(drawing.bounds)")
        #expect(drawing.bounds.minX > 30 && drawing.bounds.minX < 50)
        let times = drawing.strokes.map(\.path.creationDate)
        #expect(times == times.sorted())
    }

    @Test(arguments: ["HEALTH", "HEALTH MAN THE LINE", "MEAN"]) func wordsAreRead(_ text: String) async throws {
        let ink = ink(text), clock = ContinuousClock()
        var words: String?
        let time = await clock.measure { words = await StrokeWords.read(ink, languages: ["en-US"]) }
        let seen = try await WordReader.read(ink, languages: ["en-US"])
        print("STROKES “\(words ?? "–")” in \(time), PICTURE “\(seen.text)” for \(text)")
        if #available(iOS 27, *) {
            #if compiler(>=6.4)
            #expect(words?.uppercased() == text)
            #endif
        } else {
            #expect(words == nil)
        }
    }

    /// Two at the same time don't mix up their drawings.
    @Test func everyoneGetsTheirOwnWords() async {
        let texts = ["HEALTH", "MEAN", "THE LINE", "MAN"]
        let found = await withTaskGroup(of: (Int, String?).self) { group in
            for (number, text) in texts.enumerated() {
                let ink = ink(text)
                group.addTask { (number, await StrokeWords.read(ink, languages: ["en-US"])) }
            }
            return await group.reduce(into: [Int: String?]()) { $0[$1.0] = $1.1 }
        }
        for (number, text) in texts.enumerated() {
            if let words = found[number] ?? nil { #expect(words.uppercased() == text) }
        }
    }

    @Test func aLanguageThatItDoesNotKnowIsLeftToTheOther() async {
        #expect(await StrokeWords.read(ink("MEAN"), languages: ["xx"]) == nil)
        #expect(await StrokeWords.read([], languages: ["en-US"]) == nil)
    }

    @Test func aWordOfTheCardsCountsWhenBothReadersNearlySayIt() {
        let names = ["Jacobian", "Bellman", "softmax", "Q-learning"]
        #expect(OwnWords.agreed("the Jacobean, of f", seen: "the Jacobian, of f", names: names) == "the Jacobian, of f")
        #expect(OwnWords.agreed("The Bell man", seen: "The Bellman", names: names) == "The Bell man")
        #expect(OwnWords.agreed("Sofimax is smooth", seen: "softmax is smooth", names: names) == "Softmax is smooth")
        // The picture alone is not enough, and neither are the lines.
        #expect(OwnWords.agreed("a better way", seen: "a Bellman way", names: names) == "a better way")
        #expect(OwnWords.agreed("the Jacobean", seen: "the Jacobean", names: names) == "the Jacobean")
        #expect(OwnWords.agreed("two Jacobians", seen: "two Jacobian", names: names) == "two Jacobians")
        #expect(OwnWords.agreed("", seen: "Bellman", names: names) == "")
    }

    /// "HE AL TH MAN", as the picture of wide letters is read.
    @Test func aTornWordIsJoined() {
        let known: Set<String> = ["he", "heal", "health", "man", "in", "to", "into", "the", "then", "is"]
        func joined(_ texts: [String], gaps: [CGFloat]) -> String {
            var x: CGFloat = 0, words: [RowPart.Word] = [], strokes: [CGRect] = []
            for (number, text) in texts.enumerated() {
                if number > 0 { x += gaps[number - 1] }
                let start = x
                for _ in text {
                    strokes.append(CGRect(x: x, y: 0, width: 20, height: 40))
                    x += 24
                }
                x -= 4
                words.append(RowPart.Word(text: text, rect: CGRect(x: start - 3, y: 0, width: x - start + 6, height: 40)))
            }
            return TornWords.joined(words, strokes: strokes, isWord: known.contains).map(\.text).joined(separator: " ")
        }
        #expect(joined(["HE", "AL", "TH", "MAN"], gaps: [14, 14, 32]) == "HEALTH MAN")
        #expect(joined(["the", "HE", "ALTH,"], gaps: [32, 14]) == "the HEALTH,")
        // Real words stay, and so does a sign of a formula and what is far away.
        #expect(joined(["in", "to"], gaps: [14]) == "in to")
        #expect(joined(["the", "n", "is"], gaps: [14, 14]) == "the n is")
        #expect(joined(["HE", "ALTH"], gaps: [32]) == "HE ALTH")
    }

    @Test(arguments: [("abc", "abc", 0), ("abc", "abd", 1), ("abc", "ab", 1), ("", "ab", 2), ("abcdef", "a", 3)])
    func wrongLettersAreCounted(_ one: String, _ other: String, _ count: Int) {
        #expect(OwnWords.distance(one, other, most: 2) == count)
    }
}
