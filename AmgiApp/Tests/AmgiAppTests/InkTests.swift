import AnkiClients
import AnkiKit
import AppCore
import Dependencies
import Foundation
import PencilKit
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import ReviewCore
@testable import ReviewFeature

/// A short line as the pencil would leave it.
@MainActor
private func line(from start: CGPoint, to end: CGPoint, color: UIColor = .black) -> PKStroke {
    let points = (0...12).map { step in
        let part = CGFloat(step) / 12
        return PKStrokePoint(
            location: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part),
            timeOffset: Double(step) * 0.01, size: CGSize(width: 4, height: 4),
            opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
        )
    }
    return PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 0)))
}

@MainActor
private func drawing(_ count: Int = 1) -> PKDrawing {
    PKDrawing(strokes: (0..<count).map {
        line(from: CGPoint(x: 20, y: 20 + 30 * $0), to: CGPoint(x: 220, y: 40 + 30 * $0))
    })
}

@MainActor
private func canvases(in view: UIView) -> [PKCanvasView] {
    ((view as? PKCanvasView).map { [$0] } ?? []) + view.subviews.flatMap { canvases(in: $0) }
}

@MainActor
@Suite("Ink history")
struct InkNotebookTests {
    private func position(_ card: Int64, reviewed: Int, undone: Int = 0) -> InkNotebook.Position {
        InkNotebook.Position(cardId: CardID(card), reviewed: reviewed, undone: undone)
    }

    @Test func undoAndRedoWalkThroughTheStrokes() {
        let first = drawing(1), second = drawing(2)
        var sheet = InkSheet()
        sheet.record(first)
        sheet.record(second)
        sheet.undo()
        #expect(sheet.drawing == first)
        sheet.undo()
        #expect(sheet.isEmpty && !sheet.canUndo && sheet.canRedo)
        sheet.redo()
        #expect(sheet.drawing == first)
        sheet.clear()
        #expect(sheet.isEmpty)
        sheet.undo()
        #expect(sheet.drawing == first)
    }

    @Test func nextCardStartsCleanAndUndoneReviewBringsInkBack() {
        let first = drawing(1), second = drawing(3)
        var book = InkNotebook()
        #expect(!book.move(to: position(1, reviewed: 0)))
        book[.page].record(first)
        #expect(book.move(to: position(1, reviewed: 1)))
        #expect(book[.page].isEmpty)
        #expect(book.move(to: position(2, reviewed: 1)))
        book[.page].record(second)
        // The counters change first, the card follows.
        #expect(!book.move(to: position(2, reviewed: 0, undone: 1)))
        #expect(book[.page].drawing == second)
        #expect(book.move(to: position(1, reviewed: 0, undone: 1)))
        #expect(book[.page].drawing == first)
    }

    @Test func sameCardAfterAgainStartsClean() {
        let ink = drawing()
        var book = InkNotebook()
        _ = book.move(to: position(1, reviewed: 0))
        book[.card].record(ink)
        #expect(book.move(to: position(1, reviewed: 1)))
        #expect(book[.card].isEmpty)
        #expect(book.move(to: position(1, reviewed: 0, undone: 1)))
        #expect(book[.card].drawing == ink)
    }

    @Test func missingCardKeepsTheInk() {
        var book = InkNotebook()
        _ = book.move(to: position(1, reviewed: 0))
        book[.page].record(drawing())
        #expect(!book.move(to: InkNotebook.Position(cardId: nil, reviewed: 0, undone: 0)))
        #expect(!book[.page].isEmpty)
    }

    @Test func paperKeepsFreeSpaceBelowTheInk() {
        let viewport = CGSize(width: 600, height: 800)
        #expect(InkPaper.size(viewport: viewport, ink: nil) == CGSize(width: 600, height: 1600))
        #expect(InkPaper.size(viewport: viewport, ink: CGRect(x: 0, y: 0, width: 900, height: 2000))
            == CGSize(width: 900, height: 2800))
    }

    @Test func settingsSurviveARestart() throws {
        let name = "InkNotebookTests.settings"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let ink = InkModel(defaults: defaults)
        #expect(ink.placement == .off)
        ink.toggle()
        #expect(ink.placement == .page)
        ink.setPlacement(.card)
        ink.toggle()
        let next = InkModel(defaults: defaults)
        #expect(next.placement == .off)
        next.toggle()
        #expect(next.placement == .card)
    }
}

@MainActor
@Suite("Ink on screen", .serialized, .timeLimit(.minutes(2)))
struct InkScreenTests {
    private func show(_ controller: UIViewController, size: CGSize) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    @Test func webCardInkCoversTheCardAndKeepsThePencilFromScrolling() async throws {
        let name = "InkScreenTests.web"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let ink = InkModel(defaults: defaults)
        let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        scroll.contentSize = CGSize(width: 400, height: 900)
        let coordinator = CardWebView(html: "").makeCoordinator()
        let web = WKWebView(frame: scroll.frame)
        coordinator.updateInk(ink, state: ink.canvasState(for: .card), in: web)
        #expect(coordinator.inkLayer == nil)

        ink.setPlacement(.card)
        let layer = InkWebLayer(ink: ink, scrollView: scroll)
        layer.apply(ink.canvasState(for: .card))
        let canvas = try #require(canvases(in: scroll).first)
        #expect(canvas.frame == CGRect(x: 0, y: 0, width: 400, height: 900))
        #expect(!canvas.isHidden)
        #expect(canvas.drawingPolicy == .pencilOnly)
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        let finger = NSNumber(value: UITouch.TouchType.direct.rawValue)
        #expect(!scroll.panGestureRecognizer.allowedTouchTypes.contains(pencil))
        #expect(scroll.panGestureRecognizer.allowedTouchTypes.contains(finger))

        // The answer makes the card longer.
        scroll.contentSize = CGSize(width: 400, height: 2400)
        #expect(canvas.frame.height == 2400)

        // Ink the app sets is not the user's and must not enter the history.
        canvas.drawing = drawing()
        canvas.delegate?.canvasViewDrawingDidChange?(canvas)
        #expect(!ink.sheet(on: .card).canUndo)
        canvas.delegate?.canvasViewDidBeginUsingTool?(canvas)
        canvas.delegate?.canvasViewDrawingDidChange?(canvas)
        #expect(ink.sheet(on: .card).drawing.strokes.count == 1)
        ink.undo(on: .card)
        layer.apply(ink.canvasState(for: .card))
        #expect(canvas.drawing.strokes.isEmpty)

        ink.toggle()
        layer.apply(ink.canvasState(for: .card))
        #expect(canvas.isHidden)
        #expect(scroll.panGestureRecognizer.allowedTouchTypes.contains(pencil))
    }

    @Test(arguments: ["page", "card"], [CGSize(width: 1366, height: 1024), CGSize(width: 1024, height: 1366)])
    func reviewerShowsWriting(placement: String, size: CGSize) async throws {
        let defaults = UserDefaults.standard
        defaults.set(placement, forKey: ReviewPreferences.Keys.inkPlacement)
        defer { defaults.removeObject(forKey: ReviewPreferences.Keys.inkPlacement) }

        try await withDependencies {
            $0.context = .preview
            $0.mediaClient.folderURL = { nil }
        } operation: {
            let question = "<p>Write the policy gradient theorem and explain each term.</p>"
            let answer = "<hr>\\[\\nabla_\\theta J(\\theta) = \\mathbb{E}_{\\pi_\\theta}\\left[\\nabla_\\theta \\log \\pi_\\theta(a|s)\\, Q^{\\pi}(s,a)\\right]\\]"
            let session = ReviewSession.preview(showAnswer: true, front: question, back: question + answer)
            session.currentQueuedCard = QueuedReviewCard.preview(cardId: CardID(1), noteId: NoteID(1), ord: 0)
            let host = UIHostingController(rootView: ReviewContent(
                session: session, showRemainingDays: true, autoMatchCardBackground: false,
                openLinksExternally: true, cardContentAlignment: "center", tapLookup: false,
                showNextReviewTime: true, destination: .constant(nil), onDismiss: {}
            ))
            let window = try show(host, size: size)
            defer { window.isHidden = true }

            let id = "review.ink.\(placement)"
            let deadline = ContinuousClock.now.advanced(by: .seconds(20))
            func canvas() -> PKCanvasView? {
                canvases(in: host.view).first { $0.accessibilityIdentifier == id && !$0.isHidden && $0.bounds.height > 100 }
            }
            while canvas() == nil {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(100))
            }
            let paper = try #require(canvas())
            paper.drawing = PKDrawing(strokes: (0..<5).map {
                line(from: CGPoint(x: 60, y: 260 + 40 * $0), to: CGPoint(x: 380, y: 240 + 40 * $0),
                     color: $0 == 2 ? .systemRed : .black)
            })
            paper.delegate?.canvasViewDidBeginUsingTool?(paper)
            paper.delegate?.canvasViewDrawingDidChange?(paper)
            // MathJax and the ink both render outside this process.
            try await Task.sleep(for: .seconds(4))
            let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let data = try #require(image.pngData())
            Attachment.record(data, named: "review-\(placement)-\(Int(size.width))x\(Int(size.height)).png")
            #expect(canvas() === paper)
        }
    }
}
