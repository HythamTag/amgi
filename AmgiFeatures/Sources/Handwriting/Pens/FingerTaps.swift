//
//  FingerTaps.swift
//  Handwriting
//

package import CoreGraphics
package import Foundation
package import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tells a short tap of two or three fingers from everything else that a hand
/// does on the paper. Such a tap undoes something, so in doubt it is none.
package struct FingerTaps<ID: Hashable> {
    package enum Answer: Equatable, Sendable { case wait, no, tap(fingers: Int) }

    private struct Finger {
        let start: CGPoint
        let time: TimeInterval
        var isUp = false
    }

    private var fingers: [ID: Finger] = [:]
    /// Between the first finger and the last one, in seconds.
    private static var together: TimeInterval { 0.15 }
    /// A hand that comes to rest stays for longer.
    private static var longest: TimeInterval { 0.35 }
    /// Points on the screen: more is a way to scroll or zoom.
    private static var room: CGFloat { 12 }
    /// Fingers of one hand are never further apart.
    private static var reach: CGFloat { 400 }

    package init() {}

    package var count: Int { fingers.count }

    package mutating func down(_ id: ID, at place: CGPoint, time: TimeInterval) -> Answer {
        let isOneTap = fingers.values.allSatisfy { other in
            !other.isUp && time - other.time <= Self.together && hypot(place.x - other.start.x, place.y - other.start.y) <= Self.reach
        }
        guard isOneTap, fingers.count < 3 else { return .no }
        fingers[id] = Finger(start: place, time: time)
        return .wait
    }

    package func move(_ id: ID, to place: CGPoint) -> Answer {
        guard let finger = fingers[id] else { return .wait }
        return hypot(place.x - finger.start.x, place.y - finger.start.y) <= Self.room ? .wait : .no
    }

    package mutating func up(_ id: ID, at place: CGPoint, time: TimeInterval) -> Answer {
        guard let finger = fingers[id] else { return .wait }
        // One finger alone means something else, and others wait to hear it.
        guard fingers.count > 1, time - finger.time <= Self.longest, move(id, to: place) == .wait else { return .no }
        fingers[id]?.isUp = true
        return fingers.values.allSatisfy(\.isUp) ? .tap(fingers: fingers.count) : .wait
    }
}

/// Hears that tap on a paper. It never holds up a line, a scroll or a tap with
/// one finger.
final class FingerTapRecognizer: UIGestureRecognizer {
    /// Checked throughout the tap, since the Pencil can land after the fingers.
    var isPossible: (() -> Bool)?
    /// How many fingers it was.
    private(set) var fingers = 0
    private var taps = FingerTaps<ObjectIdentifier>()

    init(onTap: @escaping @MainActor (Int) -> Void) {
        self.onTap = onTap
        super.init(target: nil, action: nil)
        addTarget(self, action: #selector(tapped))
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        delaysTouchesEnded = false
    }

    private let onTap: @MainActor (Int) -> Void

    @objc private func tapped() { if state == .recognized { onTap(fingers) } }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard accepts(touches, with: event) else { return fail() }
        for touch in touches { take(taps.down(ObjectIdentifier(touch), at: touch.location(in: nil), time: touch.timestamp)) }
        if (event.allTouches ?? []).count(where: \.isDown) > taps.count { fail() }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard accepts(touches, with: event) else { return fail() }
        for touch in touches { take(taps.move(ObjectIdentifier(touch), to: touch.location(in: nil))) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard accepts(touches, with: event) else { return fail() }
        for touch in touches { take(taps.up(ObjectIdentifier(touch), at: touch.location(in: nil), time: touch.timestamp)) }
    }

    private func accepts(_ touches: Set<UITouch>, with event: UIEvent) -> Bool {
        guard state == .possible, isPossible?() != false else { return false }
        let current = (event.allTouches ?? []).filter(\.isDown)
        return !touches.union(current).contains { $0.type == .pencil || $0.isPalm }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { fail() }

    override func reset() {
        super.reset()
        taps = FingerTaps()
    }

    private func take(_ answer: FingerTaps<ObjectIdentifier>.Answer) {
        switch answer {
        case .wait: break
        case .no: fail()
        case .tap(let count):
            guard state == .possible else { return }
            fingers = count
            state = .recognized
        }
    }

    private func fail() { if state == .possible { state = .failed } }

    /// The paper that began to move is stronger. A finger that may draw is not:
    /// its line begins with every touch.
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer }

    /// Otherwise two fingers would also be a tap of one.
    override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool { other is UITapGestureRecognizer }
}

package extension UITouch {
    /// Still on the screen.
    var isDown: Bool { phase != .ended && phase != .cancelled }

    /// The side of a hand is larger than a finger.
    var isPalm: Bool { type == .direct && majorRadius > 45 }
}
