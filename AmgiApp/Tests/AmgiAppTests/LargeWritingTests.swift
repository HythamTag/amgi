import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import SubjectsFeature

@Suite("Draft paper and writing in large")
struct LargeWritingTests {
    private let paper = CGSize(width: 1000, height: 750), size = CGSize(width: 340, height: 48)

    private func spot(_ middle: CGPoint = CGPoint(x: 500, y: 300)) -> LargeSpot {
        LargeSpot(page: 0, middle: middle, size: size, in: paper, isBoard: false)
    }

    @Test func itMovesOnAtTheEndOfTheLine() {
        var spot = spot()
        #expect(spot.rect.minX == 40)
        let atStart = spot.follow(CGRect(x: 100, y: 280, width: 150, height: 20), in: paper)
        let atEnd = spot.follow(CGRect(x: 280, y: 280, width: 60, height: 20), in: paper)
        #expect(!atStart)
        #expect(atEnd)
        // The last word stays in sight.
        #expect((spot.rect.minX - 255).magnitude < 0.01)
        // A line somewhere else on the page changes nothing.
        let elsewhere = spot.follow(CGRect(x: 900, y: 700, width: 60, height: 20), in: paper)
        #expect(!elsewhere)
    }

    @Test func itStaysOnThePage() {
        var spot = spot()
        for _ in 0..<20 { spot.goOn(in: paper) }
        #expect(spot.isAtEnd(in: paper))
        let goesOn = spot.follow(CGRect(x: 960, y: 280, width: 38, height: 10), in: paper)
        #expect(!goesOn)
        spot.nextLine(in: paper)
        #expect(spot.rect.minX == 40)
        for _ in 0..<30 { spot.nextLine(in: paper) }
        #expect(spot.rect.maxY == 750)
        spot.move(to: CGPoint(x: 600, y: -30), in: paper)
        #expect(spot.rect.origin == CGPoint(x: 600, y: 0))
        spot.nextLine(in: paper)
        #expect(spot.rect.minX == 600)
    }

    @MainActor @Test func theDraftStaysUntilThereIsANewSheet() throws {
        let folder = WritingFolder(url: URL.temporaryDirectory.appending(path: "draft-\(UUID().uuidString)", directoryHint: .isDirectory))
        let line = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: [
            PKStrokePoint(location: .zero, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1),
            PKStrokePoint(location: CGPoint(x: 90, y: 9), timeOffset: 0.1, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        ], creationDate: Date(timeIntervalSince1970: 0)))
        let draft = DraftPaper(folder: folder)
        #expect(draft.isEmpty)
        draft.write(PKDrawing(strokes: [line]))
        draft.save()
        let again = DraftPaper(folder: folder)
        #expect(again.ink.strokes.count == 1)
        again.replace(with: PKDrawing())
        #expect(DraftPaper(folder: folder).isEmpty)
        #expect(folder.loadDraft() == nil)
    }
}
