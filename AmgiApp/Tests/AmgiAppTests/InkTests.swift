import AnkiClients
import AnkiKit
import AppCore
@testable import AppShared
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
    let strokes = (0..<count).map { number -> PKStroke in
        let top = CGFloat(20 + 30 * number)
        return line(from: CGPoint(x: 20, y: top), to: CGPoint(x: 220, y: top + 20))
    }
    return PKDrawing(strokes: strokes)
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

    @Test func nextCardStartsCleanAndUndoneReviewBringsInkBack() {
        let first = drawing(1), second = drawing(3)
        var book = InkNotebook()
        var changed = book.move(to: position(1, reviewed: 0))
        #expect(!changed)
        book[.page] = first
        changed = book.move(to: position(1, reviewed: 1))
        #expect(changed)
        #expect(book[.page].strokes.isEmpty)
        changed = book.move(to: position(2, reviewed: 1))
        #expect(changed)
        book[.page] = second
        // The counters change first, the card follows.
        changed = book.move(to: position(2, reviewed: 0, undone: 1))
        #expect(!changed)
        #expect(book[.page] == second)
        changed = book.move(to: position(1, reviewed: 0, undone: 1))
        #expect(changed)
        #expect(book[.page] == first)
    }

    @Test func sameCardAfterAgainStartsClean() {
        let ink = drawing()
        var book = InkNotebook()
        _ = book.move(to: position(1, reviewed: 0))
        book[.card] = ink
        var changed = book.move(to: position(1, reviewed: 1))
        #expect(changed)
        #expect(book[.card].strokes.isEmpty)
        changed = book.move(to: position(1, reviewed: 0, undone: 1))
        #expect(changed)
        #expect(book[.card] == ink)
    }

    @Test func missingCardKeepsTheInk() {
        var book = InkNotebook()
        _ = book.move(to: position(1, reviewed: 0))
        book[.page] = drawing()
        let changed = book.move(to: InkNotebook.Position(cardId: nil, reviewed: 0, undone: 0))
        #expect(!changed)
        #expect(!book[.page].strokes.isEmpty)
    }

    @Test func paperKeepsFreeSpaceBelowTheInk() {
        let viewport = CGSize(width: 600, height: 800)
        #expect(InkPaper.size(viewport: viewport, ink: nil) == CGSize(width: 600, height: 1600))
        #expect(InkPaper.size(viewport: viewport, ink: CGRect(x: 0, y: 0, width: 900, height: 2000))
            == CGSize(width: 900, height: 2800))
    }

    @Test func theCanvasCoversTheScreenButNotTheWholeSheet() {
        let sheet = CGSize(width: 6000, height: 9000)
        let screen = CGSize(width: 1000, height: 800)
        var frame = CGRect.zero
        for y in stride(from: -200.0, through: 8400, by: 37) {
            let visible = CGRect(origin: CGPoint(x: y / 2, y: y), size: screen)
            let next = InkWindow.frame(sheet: sheet, visible: visible, current: frame)
            #expect(next.size == CGSize(width: 1500, height: 1200))
            #expect(CGRect(origin: .zero, size: sheet).contains(next))
            #expect(next.insetBy(dx: -1, dy: -1).contains(visible.intersection(CGRect(origin: .zero, size: sheet))))
            frame = next
        }
        // It stays put while the screen moves inside it.
        #expect(InkWindow.frame(sheet: sheet, visible: CGRect(origin: CGPoint(x: frame.minX + 5, y: frame.minY + 5), size: screen), current: frame) == frame)
        // A small sheet is covered as a whole, also while it is off screen.
        let small = CGSize(width: 900, height: 500)
        #expect(InkWindow.frame(sheet: small, visible: CGRect(x: 0, y: 3000, width: 1000, height: 800), current: .zero) == CGRect(origin: .zero, size: small))
    }

    @Test func pencilWritesOnTheCardWithoutAnySetup() throws {
        let name = "InkNotebookTests.settings"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(InkModel(defaults: defaults, supportsPencil: false).placement == .off)

        let ink = InkModel(defaults: defaults, supportsPencil: true)
        #expect(ink.placement == .card)
        #expect(!ink.showsPalette)
        // The first stroke brings the tools up, putting them away keeps writing on.
        ink.strokeEnded(on: InkCanvasView())
        #expect(ink.showsPalette)
        ink.togglePalette()
        #expect(!ink.showsPalette && ink.placement == .card)
        ink.strokeEnded(on: InkCanvasView())
        #expect(!ink.showsPalette)

        ink.setPlacement(.page)
        ink.setPlacement(.off)
        let next = InkModel(defaults: defaults, supportsPencil: true)
        #expect(next.placement == .off && !next.showsPalette)
        next.togglePalette()
        #expect(next.placement == .page && next.showsPalette)
    }

    @Test func clearingCanBeUndoneButNotAcrossCards() {
        let ink = drawing(2)
        let canvas = InkCanvasView()
        canvas.startOver(with: ink)
        #expect(canvas.undoManager?.canUndo == false)
        canvas.replaceInk(with: PKDrawing())
        #expect(canvas.drawing.strokes.isEmpty)
        canvas.undoManager?.undo()
        #expect(canvas.drawing == ink)
        canvas.undoManager?.redo()
        #expect(canvas.drawing.strokes.isEmpty)
        canvas.startOver(with: PKDrawing())
        #expect(canvas.undoManager?.canUndo == false && canvas.undoManager?.canRedo == false)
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
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        return window
    }

    @Test func webCardInkCoversTheCardAndKeepsThePencilFromScrolling() async throws {
        let name = "InkScreenTests.web"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let ink = InkModel(defaults: defaults, supportsPencil: false)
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

        // The answer makes the card longer. The canvas stays about as large
        // as the screen and follows it, with the ink in the same place.
        scroll.contentSize = CGSize(width: 400, height: 2400)
        #expect(canvas.contentSize.height == 2400)
        #expect(canvas.frame.height == 900)
        scroll.contentOffset.y = 1800
        #expect(canvas.frame.contains(CGRect(x: 0, y: 1800, width: 400, height: 600)))
        #expect(canvas.contentOffset == canvas.frame.origin)
        #expect(canvas.convert(CGPoint(x: 20, y: 2000), to: scroll) == CGPoint(x: 20, y: 2000))
        scroll.contentOffset.y = 0
        #expect(canvas.frame.minY == 0)

        // New ink is kept, and the next card starts on clean paper.
        ink.move(to: InkNotebook.Position(cardId: CardID(1), reviewed: 0, undone: 0))
        canvas.drawing = drawing()
        canvas.delegate?.canvasViewDrawingDidChange?(canvas)
        #expect(ink.drawing(on: .card).strokes.count == 1)
        ink.move(to: InkNotebook.Position(cardId: CardID(2), reviewed: 1, undone: 0))
        layer.apply(ink.canvasState(for: .card))
        #expect(canvas.drawing.strokes.isEmpty)
        #expect(ink.drawing(on: .card).strokes.isEmpty)

        ink.setPlacement(.off)
        layer.apply(ink.canvasState(for: .card))
        #expect(canvas.isHidden)
        #expect(scroll.panGestureRecognizer.allowedTouchTypes.contains(pencil))
    }

    /// One page from top to bottom: question, writing, answer.
    @Test(arguments: ["<hr id=answer>", "<hr class=divider>"], [400.0, 1500.0])
    func answerStartsBelowTheWriting(divider: String, end: Double) async throws {
        let name = "InkScreenTests.answer"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let ink = InkModel(defaults: defaults, supportsPencil: true)
        try await withDependencies {
            $0.mediaClient.folderURL = { nil }
        } operation: {
            let question = "<p id=q>Where is the robot?</p>"
            @MainActor func card(answer: Bool) -> CardWebView {
                CardWebView(
                    html: answer ? question + divider + "<p id=a>At (3, 4)</p>" : question,
                    autoplayEnabled: false, isAnswerSide: answer, contentAlignment: .top,
                    ink: ink, inkState: ink.canvasState(for: .card)
                )
            }
            let coordinator = card(answer: false).makeCoordinator()
            let web = card(answer: false).makeWebView(coordinator: coordinator)
            web.frame = CGRect(x: 0, y: 0, width: 800, height: 1000)
            let controller = UIViewController()
            controller.view.addSubview(web)
            let window = try show(controller, size: web.frame.size)
            defer {
                window.isHidden = true
                CardWebView.dismantleWebView(web, coordinator: coordinator)
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(20))
            @MainActor func top(of id: String) async throws -> Double {
                let script = "(() => { const e = document.getElementById('\(id)'); return e && getComputedStyle(qa).opacity === '1' ? e.getBoundingClientRect().top + scrollY : -1; })()"
                while true {
                    let result = try? await web.evaluateJavaScript(script)
                    if let top = result as? Double, top >= 0 { return top }
                    try #require(ContinuousClock.now < deadline)
                    try await Task.sleep(for: .milliseconds(50))
                }
            }

            card(answer: false).updateWebView(web, coordinator: coordinator)
            let questionTop = try await top(of: "q")
            let canvas = try #require(canvases(in: web).first)
            canvas.drawing = PKDrawing(strokes: [
                line(from: CGPoint(x: 60, y: 120), to: CGPoint(x: 300, y: 120)),
                line(from: CGPoint(x: 60, y: end), to: CGPoint(x: 300, y: end)),
            ])
            canvas.delegate?.canvasViewDrawingDidChange?(canvas)
            // There is always paper to go on writing.
            while web.scrollView.contentSize.height < end + 400 {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(canvas.contentSize.height >= web.scrollView.contentSize.height - 1)

            card(answer: true).updateWebView(web, coordinator: coordinator)
            let answerTop = try await top(of: "a")
            #expect(answerTop > end)
            #expect(answerTop < end + 200)
            #expect(try await top(of: "q") == questionTop)
        }
    }

    @Test func fingerTapReachesTheCardUnderTheInk() async throws {
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        let controller = UIViewController()
        controller.view.addSubview(web)
        let window = try show(controller, size: CGSize(width: 400, height: 600))
        defer { window.isHidden = true }
        web.loadHTMLString("""
            <meta name="viewport" content="width=device-width"><body style="margin:0">
            <button style="display:block;width:400px;height:100px" onclick="document.title='pressed'">Play</button>
            <a style="display:block;height:100px" href="https://example.org/page">Link</a><p>Text</p></body>
            """, baseURL: nil)
        let deadline = ContinuousClock.now.advanced(by: .seconds(20))
        while (try? await web.evaluateJavaScript("document.querySelector('p') !== null") as? Bool) != true {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(50))
        }
        func tap(_ y: Double) async throws -> String? {
            try await web.callAsyncJavaScript(
                CardWebViewCoordinator.forwardTapScript,
                arguments: ["px": 50.0, "py": y], contentWorld: CardWebViewCoordinator.linkWorld
            ) as? String
        }
        #expect(try await tap(50) == nil)
        #expect(try await web.evaluateJavaScript("document.title") as? String == "pressed")
        #expect(try await tap(150) == "https://example.org/page")
        #expect(try await tap(500) == nil)
    }

    @Test(arguments: ["page", "card"], [CGSize(width: 1366, height: 1024), CGSize(width: 1024, height: 1366)])
    func reviewerShowsWriting(placement: String, size: CGSize) async throws {
        let defaults = UserDefaults.standard
        defaults.set(placement, forKey: ReviewPreferences.Keys.inkPlacement)
        defaults.set(true, forKey: ReviewPreferences.Keys.inkShowsPalette)
        defer {
            defaults.removeObject(forKey: ReviewPreferences.Keys.inkPlacement)
            defaults.removeObject(forKey: ReviewPreferences.Keys.inkShowsPalette)
        }

        try await withDependencies {
            $0.context = .preview
            $0.mediaClient.folderURL = { nil }
        } operation: {
            try await writeInReviewer(placement: placement, size: size)
        }
    }

    private func writeInReviewer(placement: String, size: CGSize) async throws {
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
        let strokes = (0..<5).map { (row: Int) -> PKStroke in
            let y = CGFloat(260 + 40 * row)
            let color: UIColor = row == 2 ? .systemRed : .black
            return line(from: CGPoint(x: 60, y: y), to: CGPoint(x: 380, y: y - 20), color: color)
        }
        paper.drawing = PKDrawing(strokes: strokes)
        paper.delegate?.canvasViewDrawingDidChange?(paper)
        // MathJax and the ink both render outside this process.
        try await Task.sleep(for: .seconds(4))
        // The palette lives in a window of its own.
        let all: [UIWindow] = window.windowScene?.windows ?? [window]
        let windows = all.filter { !$0.isHidden }.sorted { $0.windowLevel < $1.windowLevel }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            for layer in windows { layer.drawHierarchy(in: layer.frame, afterScreenUpdates: true) }
        }
        let data = try #require(image.pngData())
        Attachment.record(data, named: "review-\(placement)-\(Int(size.width))x\(Int(size.height)).png")
        #expect(canvas() === paper)
        // Apple's palette follows the first responder.
        #expect(paper.isFirstResponder)
    }
}
