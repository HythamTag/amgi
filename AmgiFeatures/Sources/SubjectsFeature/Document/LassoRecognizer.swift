//
//  LassoRecognizer.swift
//  SubjectsFeature
//

import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Follows the pencil, or a finger that draws, around what it wants to choose.
/// The lasso of PencilKit only knows ink, and typed words would stay behind.
final class LassoRecognizer: UIGestureRecognizer {
    /// Whether a loop can start there. What has a frame is moved instead.
    var mayStart: ((CGPoint) -> Bool)?
    /// The line so far, in the view.
    private(set) var points: [CGPoint] = []
    private var finger: UITouch?
    /// Shorter ones are a tap.
    private static let least: CGFloat = 6

    /// A straight line across something means the box around it: it is faster
    /// than a loop.
    static func area(of points: [CGPoint]) -> CGPath? {
        guard let first = points.first, let last = points.last, points.count > 2 else { return nil }
        let length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }
        let path = CGMutablePath()
        if length < hypot(last.x - first.x, last.y - first.y) * 1.2 {
            path.addRect(CGRect(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y)))
        } else {
            path.addLines(between: points)
            path.closeSubpath()
        }
        return path
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            guard finger == nil else {
                // Two fingers move the paper. A hand beside the pencil means
                // nothing.
                if finger?.type == .pencil { ignore(touch, for: event) } else { state = state == .possible ? .failed : .cancelled }
                continue
            }
            let place = touch.location(in: view)
            guard mayStart?(place) != false else {
                state = .failed
                return
            }
            finger = touch
            points = [place]
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        points += (event.coalescedTouches(for: finger) ?? [finger]).map { $0.location(in: view) }
        guard state == .possible else { return state = .changed }
        if let first = points.first, let last = points.last, hypot(last.x - first.x, last.y - first.y) > Self.least { state = .began }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        finger = nil
        points = []
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { !(other is UIPinchGestureRecognizer || other is UIPanGestureRecognizer) }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { other is UIPinchGestureRecognizer }
}
