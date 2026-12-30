//
//  PenTrail.swift
//  Handwriting
//

import PencilKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Follows the pen while it draws. It takes nothing away from the paper, and
/// the paper does not tell this much by itself.
@MainActor
final class PenTrail: NSObject {
    /// One line of the pen, in the coordinates of its paper.
    struct Line {
        var points: [CGPoint] = []
        var start = Date.now
        var end = Date.now
        /// The pen stands still at the end of it.
        var isHeld = false
        /// Points on the screen for one on the paper.
        var scale: CGFloat = 1
        /// More than one when the pencil lost the glass on the way.
        var pieces = 1
        /// It takes away and draws nothing.
        var isEraser = false
    }

    /// The line so far.
    var onMove: ((PKCanvasView, Line) -> Void)?
    /// Its end. `nil` when it was no line after all, such as with a second
    /// finger.
    var onEnd: ((PKCanvasView, Line?) -> Void)?
    /// It was not the end after all.
    var onGoesOn: ((PKCanvasView, Line) -> Void)?
    /// The pen came down, whatever is in the hand.
    var onDown: ((PKCanvasView, UITouch) -> Void)?

    private var line = Line()
    /// Where and when the last line ended, on the screen.
    private var last: (line: Line, place: CGPoint, time: TimeInterval)?
    private weak var canvas: PKCanvasView?
    private var anchor = CGPoint.zero
    private var lastMove = Date.distantPast
    private var watching: Task<Void, Never>?

    /// How long the pen has to stand still, and what a hand moves meanwhile.
    private static let hold: TimeInterval = 0.45, tremble: CGFloat = 3
    /// The pencil slips a little when it is lifted.
    private static let slip: CGFloat = 9

    /// Asking twice for the same paper changes nothing.
    func watch(_ canvas: PKCanvasView) {
        guard canvas.gestureRecognizers?.contains(where: { $0 is Recognizer }) != true else { return }
        let recognizer = Recognizer(target: nil, action: nil)
        recognizer.trail = self
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        canvas.addGestureRecognizer(recognizer)
    }

    fileprivate func began(_ touch: UITouch, _ event: UIEvent, on canvas: PKCanvasView) -> Bool {
        let isEraser = canvas.tool is PKEraserTool
        guard isEraser || canvas.tool is PKInkingTool, touch.type == .pencil || canvas.drawingPolicy == .anyInput else { return false }
        let place = touch.location(in: nil)
        if let last, self.canvas === canvas, touch.type == .pencil, last.line.isEraser == isEraser,
           PenCut.goesOn(from: last.place, at: last.time, to: place, at: touch.timestamp) {
            line = last.line
            line.pieces += 1
            line.isHeld = false
            onGoesOn?(canvas, line)
        } else {
            line = Line(start: Self.date(of: touch), end: Self.date(of: touch), scale: max(canvas.zoomScale, 0.01), isEraser: isEraser)
        }
        last = nil
        self.canvas = canvas
        anchor = place
        lastMove = .now
        add(touch, event, on: canvas)
        watching?.cancel()
        guard !isEraser else { return true }
        // A pen that stands still says nothing, so someone has to look.
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                self?.look()
            }
        }
        return true
    }

    fileprivate func moved(_ touch: UITouch, _ event: UIEvent, on canvas: PKCanvasView) {
        let place = touch.location(in: nil)
        if hypot(place.x - anchor.x, place.y - anchor.y) > (line.isHeld ? Self.slip : Self.tremble) {
            anchor = place
            lastMove = .now
            line.isHeld = false
        }
        // What a hand does while it stands still is no part of the shape.
        if !line.isHeld { add(touch, event, on: canvas) }
        onMove?(canvas, line)
    }

    /// - Parameter touch: `nil` when it was no line after all.
    fileprivate func ended(_ touch: UITouch?, on canvas: PKCanvasView) {
        watching?.cancel()
        if !line.isEraser { look() }
        last = touch.map { (line, $0.location(in: nil), $0.timestamp) }
        onEnd?(canvas, touch == nil ? nil : line)
    }

    private func look() {
        guard !line.isHeld, let canvas, line.points.count > 8, Date.now.timeIntervalSince(lastMove) >= Self.hold else { return }
        line.isHeld = true
        onMove?(canvas, line)
    }

    /// The pencil says more than the screen shows in one step.
    private func add(_ touch: UITouch, _ event: UIEvent, on canvas: PKCanvasView) {
        for one in event.coalescedTouches(for: touch) ?? [touch] {
            let place = one.location(in: canvas)
            line.points.append(CGPoint(x: place.x / line.scale, y: place.y / line.scale))
        }
        line.end = Self.date(of: touch)
    }

    /// When it happened, and not when someone had time to look.
    private static func date(of touch: UITouch) -> Date { Date.now.addingTimeInterval(touch.timestamp - ProcessInfo.processInfo.systemUptime) }

    /// It never recognizes anything, and nobody can stop it. When the last
    /// touch is up it gives up: one that goes on waiting can hold up others.
    private final class Recognizer: UIGestureRecognizer {
        weak var trail: PenTrail?
        private var touch: UITouch?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let canvas = view as? PKCanvasView else { return }
            let pencil = touches.first { $0.type == .pencil }
            if let down = pencil ?? touches.first, down.type == .pencil || canvas.drawingPolicy == .anyInput { trail?.onDown?(canvas, down) }
            if touch != nil {
                // A hand beside the pencil changes nothing, a second finger does.
                if touch?.type != .pencil { stop(on: canvas) }
            } else if let first = pencil ?? (touches.count == 1 ? touches.first : nil), trail?.began(first, event, on: canvas) == true {
                touch = first
            }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch, touches.contains(touch), let canvas = view as? PKCanvasView else { return }
            trail?.moved(touch, event, on: canvas)
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            touchesMoved(touches, with: event)
            finish(touches, isLine: true)
            rest(event)
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            finish(touches, isLine: false)
            rest(event)
        }

        /// The hand can lie there for longer than the pencil, and the next line
        /// comes meanwhile.
        private func rest(_ event: UIEvent) {
            let touches: Set<UITouch> = event.touches(for: self) ?? []
            if touches.contains(where: \.isDown) { return }
            if state == .possible { state = .failed }
        }

        private func finish(_ touches: Set<UITouch>, isLine: Bool) {
            guard let touch, touches.contains(touch), let canvas = view as? PKCanvasView else { return }
            self.touch = nil
            trail?.ended(isLine ? touch : nil, on: canvas)
        }

        private func stop(on canvas: PKCanvasView) {
            touch = nil
            trail?.ended(nil, on: canvas)
        }

        override func reset() {
            super.reset()
            if touch != nil, let canvas = view as? PKCanvasView { stop(on: canvas) }
        }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
}
