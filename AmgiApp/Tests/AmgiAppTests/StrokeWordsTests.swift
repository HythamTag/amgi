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
}
