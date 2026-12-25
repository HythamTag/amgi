import CoreGraphics
import Foundation
@testable import Handwriting
import PencilKit
import Testing
import UIKit
@testable import SubjectsFeature

@Suite("Writing that becomes type", .serialized)
@MainActor
struct PenTextTests {
    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: "PenTextTests.\(UUID().uuidString)")) }

    private func ink() -> PKDrawing {
        let points = [CGPoint(x: 40, y: 40), CGPoint(x: 60, y: 90), CGPoint(x: 80, y: 40)].enumerated().map { number, place in
            PKStrokePoint(location: place, timeOffset: Double(number), size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))])
    }

    @Test func whatIsThereAlreadyStaysAsItWasWritten() async throws {
        let pen = PenText(ink: ink(), defaults: try defaults())
        #expect(!pen.isTyped)
        await pen.finish()
        #expect(pen.words() == nil)
        #expect(pen.picture != nil)
    }

    @Test func nothingThatWasWrittenGetsLost() async throws {
        let pen = PenText(defaults: try defaults())
        #expect(pen.isTyped)
        #expect(pen.isEmpty)
        #expect(pen.picture == nil)
        pen.changed(ink())
        await pen.finish()
        // Whether this one letter can be read depends on the device.
        let hasWords = pen.words()?.isEmpty == false, hasPicture = pen.picture != nil
        #expect(hasWords || hasPicture)
    }

    /// The next row must not undo what was changed in the one before.
    @Test func aFinishedLineIsNotReadAgain() throws {
        let first = InkStroke.strokes(of: ink().strokes)
        let second = try #require(InkStroke(points: [CGPoint(x: 0, y: 200), CGPoint(x: 50, y: 200)]))
        let changed = ReadLine(strokes: first, kind: .formula, signs: [ReadSign("v")])
        let same = ReadLine(strokes: first, isBeside: true).known(from: [changed])
        #expect(same.signs.tex == "v")
        #expect(same.kind == .formula)
        #expect(same.isBeside)
        let longer = ReadLine(strokes: first + [second])
        #expect(longer.known(from: [changed]) == longer)
        // One that nobody could read gets another chance.
        let empty = ReadLine(strokes: first, kind: .formula)
        #expect(empty.known(from: [empty]).id == empty.id)
    }

    @Test func aDerivationRemembersItsType() throws {
        let folder = WritingFolder(url: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let id = UUID(), written = InkStroke.strokes(of: ink().strokes)
        let other = try #require(InkStroke(points: [CGPoint(x: 0, y: 200), CGPoint(x: 50, y: 230)]))
        let rows = [
            ReadLine(strokes: written, kind: .formula, signs: [ReadSign("v", sureness: 0.4, others: ["u"])]),
            ReadLine(strokes: [other], words: "so"),
        ]
        try folder.save(ink().dataRepresentation(), for: .derivation(id))
        folder.save(SavedReading(lines: rows, isShown: true), of: id)
        let saved = try #require(folder.reading(of: id))
        #expect(saved.isShown)
        // The second row was rubbed out, and the ink went through a file.
        let data = try #require(folder.ink(.derivation(id)))
        let again = InkStroke.strokes(of: try PKDrawing(data: data).strokes)
        let found = saved.lines(in: again)
        #expect(found.count == 1)
        #expect(found.first?.strokes == again)
        #expect(found.first?.signs == rows[0].signs)
        folder.save(nil, of: id)
        #expect(folder.reading(of: id) == nil)
    }

    @Test func theSwitchIsRemembered() throws {
        let defaults = try defaults()
        PenText(defaults: defaults).setTyped(false)
        #expect(!PenText(defaults: defaults).isTyped)
        // A long derivation decides only for itself.
        PenText(ink: ink(), defaults: defaults).setTyped(true)
        #expect(!PenText(defaults: defaults).isTyped)
    }

    @Test func aWrittenQuestionIsAQuestion() async {
        let model = CardMakerModel(deckID: nil)
        model.questionKind = .written
        model.answerKind = .typed
        model.answerText = "Because"
        #expect(model.hasAnswer)
        #expect(!model.canSave)
        model.questionPen.changed(ink())
        #expect(!model.questionPen.isEmpty)
        model.answerKind = .written
        #expect(!model.hasAnswer)
    }

    @Test func everyRowOfASummaryIsAPoint() async {
        let model = SummaryModel(piece: Piece(page: 0, rect: CGRect(x: 0, y: 0, width: 100, height: 100)))
        model.side = .typed
        #expect(model.isEmpty)
        model.text = "more weight for good ways\n\n no model needed "
        model.kind = .points
        #expect(await model.answer().text == "•\tmore weight for good ways\n•\tno model needed")
        model.kind = .steps
        #expect(await model.answer().text == "1.\tmore weight for good ways\n2.\tno model needed")
        model.kind = .line
        model.text = "good ways get more weight"
        #expect(await model.answer().text == "good ways get more weight")
        #expect(await model.answer().picture == nil)
    }
}
