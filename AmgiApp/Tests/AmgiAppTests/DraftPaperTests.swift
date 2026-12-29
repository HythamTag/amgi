import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import SubjectsFeature

@Suite("Draft paper")
struct DraftPaperTests {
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
