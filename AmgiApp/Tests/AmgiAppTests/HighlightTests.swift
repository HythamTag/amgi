import Foundation
import Testing
import UIKit
@testable import SubjectsFeature

@MainActor
@Suite("Highlights")
struct HighlightTests {
    private let folder = WritingFolder(url: .temporaryDirectory.appending(path: "HighlightTests-\(UUID().uuidString)", directoryHint: .isDirectory))

    /// Its first page says "A policy π(a | s) gives a probability to every
    /// action." and below that "We want the parameters θ with the highest
    /// expected return."
    private func open() throws -> DocumentModel {
        let url = try #require(TestFiles.url("Policy Gradients", "pdf"))
        return DocumentModel(file: SubjectFile(url: url, folder: ""), folder: folder)
    }

    private let probability = CGPoint(x: 450, y: 237)

    @Test func holdingAWordTakesTheWholeWord() throws {
        let model = try open()
        let word = try #require(model.words(from: probability, to: probability, on: 0))
        #expect(word.text == "probability")
        #expect(word.lines.count == 1)
        #expect(word.rect.contains(probability))
        #expect(model.words(from: CGPoint(x: 900, y: 500), to: CGPoint(x: 900, y: 500), on: 0) == nil)
    }

    @Test func draggingTakesTheWordsBetween() throws {
        let model = try open()
        let line = try #require(model.words(from: probability, to: CGPoint(x: 640, y: 237), on: 0))
        #expect(line.text == "probability to every action.")
        let expected = CGPoint(x: 637, y: 275)
        let lines = try #require(model.words(from: probability, to: expected, on: 0))
        #expect(lines.lines.count == 2)
        #expect(lines.text.hasPrefix("probability") && lines.text.hasSuffix("expected"))
        // The other way round is the same.
        let back = try #require(model.words(from: expected, to: probability, on: 0))
        #expect(back.text == lines.text)
    }

    @Test func aColourStaysAndCanChange() throws {
        let model = try open()
        let line = try #require(model.words(from: probability, to: CGPoint(x: 640, y: 237), on: 0))
        model.highlight(line, .yellow)
        model.highlight(line, .green)
        #expect(model.index.highlights.map(\.tint) == [.green])
        let found = try #require(model.highlight(at: probability, on: 0))
        #expect(model.highlight(at: probability, on: 1) == nil)
        model.highlight(model.piece(of: found), .pink)
        // A loop around nothing that is printed marks the paper itself.
        model.highlight(Piece(page: 1, rect: CGRect(x: 20, y: 480, width: 60, height: 40)), .blue)
        model.save()
        let kept = folder.loadIndex()
        #expect(kept.highlights.map(\.tint) == [.pink, .blue])
        #expect(kept.marks.map(\.page) == [0, 1])
        #expect(kept.marks.first?.title == "probability to every action.")
        model.removeHighlight(found.id)
        #expect(model.index.highlights.map(\.tint) == [.blue])
    }

    @Test func itsColourIsOnEveryPicture() async throws {
        let model = try open()
        let word = try #require(model.words(from: probability, to: probability, on: 0))
        let before = try #require(await model.picture(page: 0, rect: word.rect)?.averageColour)
        model.highlight(word, .yellow)
        let after = try #require(await model.picture(page: 0, rect: word.rect)?.averageColour)
        #expect(after.blue < before.blue - 0.1)
        #expect((after.red - before.red).magnitude < 0.1)
    }
}

private extension UIImage {
    var averageColour: (red: Double, blue: Double)? {
        let width = 40, height = 20
        guard let cgImage, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.makeImage()?.dataProvider?.data as Data? else { return nil }
        let bytes = [UInt8](data)
        guard bytes.count >= width * height * 4 else { return nil }
        var red = 0.0, blue = 0.0
        for pixel in 0..<width * height {
            red += Double(bytes[pixel * 4])
            blue += Double(bytes[pixel * 4 + 2])
        }
        return (red / Double(width * height) / 255, blue / Double(width * height) / 255)
    }
}
