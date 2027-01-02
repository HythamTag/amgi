import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import Handwriting
@testable import SubjectsFeature

/// Writing turns into type only when the pen rests.
@Suite("The pen rests", .serialized)
@MainActor
struct PenRestTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1000)

    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    // MARK: The clock

    @Test func everyLineStartsTheWaitAgain() {
        var pen = PenRest(wait: 2)
        #expect(pen.left(at: at(0)) == 0, "nobody wrote yet")
        pen.comesDown(at: at(1))
        #expect(pen.left(at: at(30)) == 2, "one long line")
        pen.goesUp(at: at(31))
        #expect(pen.left(at: at(32)) == 1)
        pen.comesDown(at: at(32.9))
        pen.goesUp(at: at(33))
        #expect(pen.left(at: at(34.9)) > 0)
        #expect(pen.left(at: at(35.01)) == 0)
    }

    @Test func aPencilAboveThePaperIsNotDone() {
        var pen = PenRest(wait: 2)
        pen.comesDown(at: at(1))
        pen.goesUp(at: at(1.2))
        for step in 0..<30 { pen.hovers(at: at(1.2 + Double(step) * 0.1)) }
        #expect(pen.left(at: at(5.9)) > 0)
        #expect(pen.left(at: at(6.2)) == 0)
        // Long after the last line it says nothing.
        pen.hovers(at: at(20))
        #expect(pen.left(at: at(20)) == 0)
    }

    @Test func whoStopsLongGetsMoreTime() {
        var pen = PenRest(wait: 2)
        var time = 0.0
        for number in 0..<16 {
            pen.comesDown(at: at(time))
            pen.goesUp(at: at(time + 0.2))
            time += number.isMultiple(of: 3) ? 1.9 : 0.4
        }
        #expect(pen.patience > 2.3 && pen.patience <= 4)
    }

    @Test func aClockThatIsSetBackStopsNothing() {
        var pen = PenRest(wait: 2)
        pen.comesDown(at: at(5000))
        pen.goesUp(at: at(5001))
        #expect(pen.left(at: at(100)) == 0)
    }

    @Test func theToolsWaitUntilThePenRests() async throws {
        let defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)")), canvas = PKCanvasView()
        defaults.set(0.6, forKey: ReaderSettings.Keys.wait)
        let tools = WritingTools(defaults: defaults, supportsPencil: true), clock = ContinuousClock()
        #expect(tools.isResting)
        tools.began(on: canvas)
        tools.ended()
        #expect(!tools.isResting)
        let writer = Task {
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(250))
                tools.began(on: canvas)
                tools.ended()
            }
        }
        let time = await clock.measure { _ = await tools.rests() }
        await writer.value
        #expect(time > .milliseconds(1550), "\(time)")
        #expect(tools.isResting)
        // Whoever is not needed any more does not wait to the end.
        tools.began(on: canvas)
        tools.ended()
        let waiting = Task { await tools.rests() }
        waiting.cancel()
        #expect(await waiting.value == false)
    }

    @Test func theWaitCanBeChosen() throws {
        let defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)"))
        #expect(ReaderSettings.wait(defaults) == 2)
        #expect(ReaderSettings.waits.contains(ReaderSettings.standardWait))
        defaults.set(5.0, forKey: ReaderSettings.Keys.wait)
        #expect(ReaderSettings.wait(defaults) == 5)
    }

    // MARK: Which lines belong together

    private static func arc(_ middle: CGPoint, _ width: Double, _ height: Double, from: Double, to: Double) -> [CGPoint] {
        (0...16).map { step -> CGPoint in
            let angle = (from + (to - from) * Double(step) / 16) * Double.pi / 180
            return CGPoint(x: middle.x + width * cos(angle), y: middle.y + height * sin(angle))
        }
    }

    private func x(_ left: Double, _ top: Double) -> [[CGPoint]] {
        [[CGPoint(x: left, y: top), CGPoint(x: left + 22, y: top + 26)], [CGPoint(x: left + 22, y: top), CGPoint(x: left, y: top + 26)]]
    }

    private func two(_ left: Double, _ top: Double, _ size: Double = 14) -> [[CGPoint]] {
        [Self.arc(CGPoint(x: left + size * 0.4, y: top + size * 0.3), size * 0.4, size * 0.3, from: 180, to: 390) + [CGPoint(x: left, y: top + size), CGPoint(x: left + size, y: top + size)]]
    }

    private func plus(_ left: Double, _ top: Double) -> [[CGPoint]] {
        [[CGPoint(x: left, y: top + 14), CGPoint(x: left + 20, y: top + 14)], [CGPoint(x: left + 10, y: top + 4), CGPoint(x: left + 10, y: top + 24)]]
    }

    private func ink(_ lines: [[CGPoint]]) -> [InkStroke] { lines.compactMap { InkStroke(points: $0) } }

    /// "x² + x²", also when the squares come last.
    @Test func theSquaresStayWithTheirFormula() {
        let letters = x(0, 100) + plus(50, 98) + x(90, 100), squares = two(26, 86) + two(116, 86)
        #expect(InkLines.numbers(ink(letters + squares)).count == 1)
        #expect(InkLines.numbers(ink(squares + letters)).count == 1)
        // The next row has squares too.
        let next = (letters + squares).map { $0.map { CGPoint(x: $0.x, y: $0.y + 76) } }
        let rows = InkLines.numbers(ink(letters + squares + next))
        #expect(rows.map(\.count) == [letters.count + squares.count, letters.count + squares.count])
    }

    @Test func repeatedReadingGroupsTheSameInkIntoTheSameRows() {
        let bounds = [
            (15, 44, 5, 22), (56, 25, 10, 11), (42, 8, 19, 5), (17, 39, 18, 16),
            (23, 3, 13, 22), (31, 5, 7, 6), (36, 22, 6, 3), (72, 43, 14, 12)
        ]
        let boxes = bounds.map { CGRect(x: $0.0, y: $0.1, width: $0.2, height: $0.3) }
        let readings = Set((0..<64).map { _ in InkLines.split(boxes) })
        #expect(readings == [[[2, 4, 5, 6], [0, 1, 3, 7]]])
    }

    @Test func aFractionIsOneFormula() {
        let bar = [[CGPoint(x: -6, y: 140), CGPoint(x: 34, y: 141)]]
        #expect(InkLines.numbers(ink(x(2, 100) + bar + x(2, 154))).count == 1)
    }

    @Test func twoColumnsAreNotOneRow() {
        let left = x(0, 100) + plus(40, 98) + x(76, 100), right = left.map { $0.map { CGPoint(x: $0.x + 420, y: $0.y) } }
        let selection = ink(left + right)
        let groups = InkLines.numbers(selection, gap: InkLines.readingGap)
        #expect(groups.count == 2)
        #expect(InkLines.split(selection, gap: InkLines.readingGap) == groups.map { $0.map { selection[$0] } })
        #expect(InkLines.numbers(selection).count == 1)
    }

    // MARK: Did the reader miss something?

    @Test func aLostSquareIsNoticed() {
        let strokes = ink(x(0, 100) + two(26, 86) + plus(50, 98) + x(90, 100))
        func misses(_ tex: String) -> Bool { InkCheck.misses(TeXSigns.split(tex).map { ReadSign($0) }, in: strokes) }
        #expect(misses("x+x"))
        #expect(!misses("x^2+x"))
        #expect(!misses("x^{2}+x"))
    }

    @Test(arguments: ["x=", "a+", "f(x", "\\frac{a}{}", "V(s)\\leftarrow", "\\sum"]) func thisIsNotDone(_ tex: String) {
        #expect(TeXSigns.split(tex).isUnfinished)
    }

    @Test(arguments: ["x=1", "x^2+y^2", "f(x)", "\\frac{a}{b}", "\\{x\\}", "n!", "V"]) func thisIsDone(_ tex: String) {
        #expect(!TeXSigns.split(tex).isUnfinished)
    }

    @Test func whatIsAddedMakesAFormulaLonger() {
        #expect(TeXSigns.isPart("x+y", of: "x^2+y^2"))
        #expect(TeXSigns.isPart("x^2+y", of: "x^{2}+y^{2}"))
        #expect(!TeXSigns.isPart("x+y", of: "x-y^2"))
        #expect(!TeXSigns.isPart("x+y+z", of: "x+y"))
    }

    // MARK: On a page

    private func notebook() throws -> DocumentModel {
        let files = SubjectFiles(root: URL.temporaryDirectory.appending(path: "rest-\(UUID().uuidString)", directoryHint: .isDirectory))
        let subject = try files.create("RL"), file = try files.createNotebook("Proofs", in: subject)
        let defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)"))
        return DocumentModel(
            file: file, folder: files.writing(on: file, of: subject), tools: WritingTools(defaults: defaults, supportsPencil: true), subject: subject.id
        )
    }

    private func stroke(_ points: [CGPoint], at time: Date) -> PKStroke {
        PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points.enumerated().map { number, point in
            PKStrokePoint(
                location: point, timeOffset: Double(number) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1
            )
        }, creationDate: time))
    }

    @Test func onlyNewRowsChangeAndTheNewestIsKnown() throws {
        let model = try notebook(), key = model.key(of: 0)
        model.setLiveType(true)
        let live = try #require(model.liveType)
        func row(_ top: Double, after seconds: Double) -> [PKStroke] {
            (x(100, top) + two(126, top - 14) + plus(150, top) + x(190, top)).enumerated().map { stroke($1, at: .now.addingTimeInterval(seconds + Double($0) * 0.1)) }
        }
        let old = row(300, after: -60), first = row(420, after: 1), second = row(540, after: 10)
        model.record(PKDrawing(strokes: old + first + second), for: key)
        let rows = live.rows(on: 0, isNewest: true)
        #expect(rows.map(\.strokes.count) == [first.count, second.count])
        #expect(rows.map(\.isNewest) == [false, true])
        // Someone went on to another page.
        #expect(live.rows(on: 0, isNewest: false).allSatisfy { !$0.isNewest })
        // A new square on old writing changes nothing there.
        model.record(PKDrawing(strokes: old + [stroke(two(214, 286)[0], at: .now.addingTimeInterval(20))]), for: key)
        #expect(live.rows(on: 0, isNewest: true).isEmpty)
    }

    @Test func aLineUnderWordsAndALoopAreNoWriting() throws {
        let model = try notebook()
        model.setLiveType(true)
        let live = try #require(model.liveType), now = Date.now.addingTimeInterval(1)
        let under = stroke([CGPoint(x: 100, y: 300), CGPoint(x: 500, y: 304)], at: now)
        model.record(PKDrawing(strokes: [under]), for: model.key(of: 0))
        #expect(live.rows(on: 0, isNewest: true).isEmpty)
        let inside = (x(200, 600) + x(260, 600)).map { stroke($0, at: now) }
        let loop = stroke(Self.arc(CGPoint(x: 240, y: 612), 90, 50, from: 0, to: 355), at: now)
        model.record(PKDrawing(strokes: inside + [loop]), for: model.key(of: 0))
        #expect(live.rows(on: 0, isNewest: true).isEmpty)
    }

    /// The square goes to the same place in the ink as on the type.
    @Test func aForgottenSquareIsPutIntoTheInk() throws {
        let old = PKDrawing(strokes: x(1000, 2000).map { stroke($0, at: .now) } + plus(1050, 1998).map { stroke($0, at: .now) })
        let ink = InkStroke.strokes(of: old.strokes).bounds
        // The type is half as large and somewhere else.
        let type = CGRect(x: 100, y: 100, width: ink.width / 2, height: ink.height / 2)
        let square = stroke(two(111, 93, 7)[0], at: .now), all = try #require(LateInk.joined([square], to: old, shownIn: type))
        #expect(all.count == old.strokes.count + 1)
        let place = InkStroke.strokes(of: [try #require(all.last)]).bounds
        #expect((place.minX - 1022).magnitude < 3 && (place.minY - (ink.minY - 14)).magnitude < 4, "\(place) in \(ink)")
        #expect((place.height - 14).magnitude < 2)
        #expect(LateInk.joined([], to: old, shownIn: type) == nil)
    }

    // MARK: Paper in a sheet

    /// A list takes the pencil to scroll, and then no line comes onto the
    /// paper.
    @Test func aListAroundThePaperNeverTakesThePencil() throws {
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue), finger = NSNumber(value: UITouch.TouchType.direct.rawValue)
        let list = UIScrollView(frame: CGRect(x: 0, y: 0, width: 600, height: 800)), defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)"))
        let tools = WritingTools(defaults: defaults, supportsPencil: true)
        let paper = PaperCanvasContainer(drawing: PKDrawing(), tools: tools, width: 700) { _ in }
        paper.frame = CGRect(x: 0, y: 0, width: 600, height: 300)
        list.addSubview(paper)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: scene)
        #expect(list.panGestureRecognizer.allowedTouchTypes.contains(pencil))
        window.addSubview(list)
        window.isHidden = false
        defer { window.isHidden = true }
        paper.layoutIfNeeded()
        #expect(!list.panGestureRecognizer.allowedTouchTypes.contains(pencil))
        #expect(list.panGestureRecognizer.allowedTouchTypes.contains(finger))
        #expect(paper.canvas.drawingPolicy == .pencilOnly)
        paper.removeFromSuperview()
        #expect(list.panGestureRecognizer.allowedTouchTypes.contains(pencil))
    }

    @Test func emptyPaperGetsAPenAndNoEraser() async throws {
        let defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)")), tools = WritingTools(defaults: defaults, supportsPencil: true)
        tools.box.hold(.eraser)
        tools.takePen()
        #expect(tools.box.held == .pen(tools.box.pen.id))
        tools.box.hold(.lasso)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: scene)
        let paper = PaperCanvasContainer(drawing: PKDrawing(), tools: tools, width: 700) { _ in }
        window.addSubview(paper)
        for _ in 0..<50 where tools.box.held == .lasso { try await Task.sleep(for: .milliseconds(20)) }
        #expect(tools.box.held == .pen(tools.box.pen.id))
    }

    /// Short lines of a finger on a map were taken for taps, and the keyboard
    /// came.
    @Test func aShortLineIsNoTap() {
        let start = CGPoint(x: 100, y: 100)
        #expect(StillTap.isStill(from: start, to: CGPoint(x: 104, y: 105)))
        #expect(!StillTap.isStill(from: start, to: CGPoint(x: 100, y: 114)))
    }

    /// The strip above the keyboard covers buttons of the page.
    @Test func aTouchBetweenTheButtonsAboveTheKeyboardIsForThePage() throws {
        let field = ItemTextView(TypedText(plain: "words"), look: TypedLook(width: 400))
        let bar = try #require(field.inputAccessoryView)
        bar.frame = CGRect(x: 0, y: 0, width: 1300, height: 50)
        bar.layoutIfNeeded()
        #expect(bar.hitTest(CGPoint(x: 800, y: 25), with: nil) == nil)
    }

    /// The paper gets another size only after the line under the pen.
    @Test func paperNeverChangesUnderThePen() async throws {
        let defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)")), tools = WritingTools(defaults: defaults, supportsPencil: true)
        let paper = PaperCanvasContainer(drawing: PKDrawing(), tools: tools, width: 700) { _ in }
        paper.frame = CGRect(x: 0, y: 0, width: 600, height: 300)
        paper.layoutIfNeeded()
        #expect(paper.canvas.frame.height == 300)
        tools.began(on: paper.canvas)
        paper.frame.size.height = 200
        paper.layoutIfNeeded()
        #expect(paper.canvas.frame.height == 300)
        tools.ended()
        for _ in 0..<50 where paper.canvas.frame.height != 200 {
            try await Task.sleep(for: .milliseconds(20))
            paper.layoutIfNeeded()
        }
        #expect(paper.canvas.frame.height == 200)
    }

    // MARK: The question of a card, and one for the AI

    /// Not even for a reader that hangs.
    @Test(.timeLimit(.minutes(1)))
    func nobodyWaitsForAnAnswerThatNeverComes() async {
        #expect(await InTime.value(within: .seconds(20)) { 7 } == 7)
        let never = await InTime.value(within: .milliseconds(200)) { () -> Int in
            await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
            return 1
        }
        #expect(never == nil)
    }

    @Test func aCardWaitsForThePenToo() async throws {
        let defaults = try #require(UserDefaults(suiteName: "PenRestTests.\(UUID().uuidString)")), canvas = PKCanvasView()
        defaults.set(0.6, forKey: ReaderSettings.Keys.wait)
        let tools = WritingTools(defaults: defaults, supportsPencil: true), pen = PenText(defaults: defaults)
        pen.tools = tools
        var lines: [PKStroke] = []
        for number in 0..<6 {
            tools.began(on: canvas)
            lines += x(40 + Double(number) * 40, 40).map { stroke($0, at: .now) }
            tools.ended()
            pen.changed(PKDrawing(strokes: lines))
            try await Task.sleep(for: .milliseconds(300))
            #expect(pen.maker == nil, "nothing is shown while someone writes")
            #expect(pen.isReading)
        }
        for _ in 0..<200 where pen.isReading { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!pen.isReading)
        #expect(!pen.isBusy)
        // Whoever is done does not wait.
        tools.began(on: canvas)
        tools.ended()
        pen.changed(PKDrawing(strokes: lines + [stroke(two(300, 30)[0], at: .now)]))
        await pen.finish()
        #expect(!pen.isReading)
        // An empty card reads nothing.
        pen.changed(PKDrawing())
        await pen.finish()
        #expect(pen.maker == nil && !pen.isBusy && pen.words() == nil)
    }
}
