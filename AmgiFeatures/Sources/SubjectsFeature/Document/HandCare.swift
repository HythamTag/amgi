//
//  HandCare.swift
//  SubjectsFeature
//

import AppCore
import Handwriting
import OSLog
import PencilKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Sees to it that a finger can always move the paper.
///
/// The paper waits for other gestures on the screen before it moves. One of
/// them can miss the end of its touch, such as when a menu closes below the
/// finger. It never ends then, and the paper waits forever. A finger that goes
/// over the paper and moves nothing shows that: everything lets go, and the
/// paper comes along with the same finger.
///
/// It takes nothing away from the others, and nothing waits for it.
final class HandCare: UIGestureRecognizer {
    /// Only the tests of the screens leave a stuck paper as it is, to find out
    /// what holds it.
    static let isOffKey = "paper.staysStuck"

    /// One finger on its way.
    struct Way {
        /// Points on the screen. Every scroll begins long before.
        static let enough: CGFloat = 48
        /// The first steps of a finger can come all at once.
        static let steps = 4
        /// Along the edges the iPad has gestures of its own.
        static let edge: CGFloat = 44

        let start: CGPoint
        private var steps = 0
        private(set) var isStuck = false

        init?(from start: CGPoint, in screen: CGRect) {
            guard screen.insetBy(dx: Self.edge, dy: Self.edge).contains(start) else { return nil }
            self.start = start
        }

        /// Only up and down: to the sides there is often nothing to see.
        mutating func move(to place: CGPoint) {
            let way = CGSize(width: abs(place.x - start.x), height: abs(place.y - start.y))
            if way.height > Self.enough / 2 { steps += 1 }
            isStuck = steps >= Self.steps && way.height >= Self.enough && way.height >= way.width
        }
    }

    private let scroll: UIScrollView
    private var finger: UITouch?
    private var way: Way?
    /// Were in the middle of something before this finger came.
    private var before: Set<ObjectIdentifier> = []
    private var hasFreed = false
    /// How often it did not help.
    private var misses = 0

    /// - Parameter scroll: the view of the paper. It keeps this one alive.
    init(for scroll: UIScrollView) {
        self.scroll = scroll
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        isEnabled = !UserDefaults.standard.bool(forKey: Self.isOffKey)
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    // MARK: The finger

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard finger == nil, Self.isAlone(event), let touch = touches.first, !touch.isPalm, let window = view?.window, movesWithOneFinger,
              !hasUse(for: touch), let new = Way(from: touch.location(in: nil), in: window.bounds)
        else { return state = .failed }
        finger = touch
        way = new
        before = Set(gestures(in: window).filter(\.isInTheMiddle).map { ObjectIdentifier($0) })
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        if isHeard(finger) {
            misses = 0
            return state = .failed
        }
        // Beside a pencil it is the hand that writes, and two fingers zoom.
        guard Self.isAlone(event), !finger.isPalm else { return state = .failed }
        way?.move(to: finger.location(in: nil))
        guard way?.isStuck == true, !hasFreed else { return }
        hasFreed = true
        // The paper itself keeps the finger, and goes on with it.
        free(sparing: moves, finger)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        if hasFreed {
            misses += 1
            free(sparing: [], nil)
        }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }

    override func reset() {
        super.reset()
        finger = nil
        way = nil
        before = []
        hasFreed = false
    }

    /// What scrolls the paper, and what zooms it.
    private var moves: [UIGestureRecognizer] {
        var moves: [UIGestureRecognizer] = [scroll.panGestureRecognizer]
        if let pinch = scroll.pinchGestureRecognizer { moves.append(pinch) }
        return moves
    }

    /// Nothing else is on the screen, no finger and no pencil.
    private static func isAlone(_ event: UIEvent) -> Bool {
        let touches: Set<UITouch> = event.allTouches ?? []
        return touches.count(where: \.isDown) == 1
    }

    /// A finger that draws needs a second one to move the paper, and a paper
    /// that is all in sight has no way to go.
    private var movesWithOneFinger: Bool {
        let pan = scroll.panGestureRecognizer
        guard pan.isEnabled, pan.minimumNumberOfTouches == 1 else { return false }
        let room = scroll.adjustedContentInset
        return scroll.contentSize.height + room.top + room.bottom > scroll.bounds.height + 1
    }

    /// Typed words, and what slides, have their own use for a finger. The pages
    /// are canvases of PencilKit: they scroll too, but not here.
    private func hasUse(for touch: UITouch) -> Bool {
        var place = touch.view
        while let view = place, view !== scroll {
            if view is UITextField || view is UITextView || view is UIControl { return true }
            if view is UIScrollView, !(view is PKCanvasView) { return true }
            place = view.superview
        }
        return false
    }

    /// Whether the paper or something on it answers the finger.
    private func isHeard(_ finger: UITouch) -> Bool {
        if moves.contains(where: \.isInTheMiddle) { return true }
        guard let own = view, let gestures = finger.gestureRecognizers else { return false }
        for gesture in gestures where gesture !== self && gesture.isInTheMiddle {
            if before.contains(ObjectIdentifier(gesture)) { continue }
            if let place = gesture.view, place.isDescendant(of: own) { return true }
        }
        return false
    }

    // MARK: Free

    /// Turned off and on, a gesture lets go of everything.
    private func free(sparing spared: [UIGestureRecognizer], _ finger: UITouch?) {
        guard let window = view?.window else { return }
        let all = gestures(in: window).filter { one in one !== self && !spared.contains { $0 === one } }
        let held = finger?.gestureRecognizers ?? []
        // For the log: who was in the middle of something, or holds a touch
        // that is not there any more, and who still waits with this finger.
        let odd = all.filter { before.contains(ObjectIdentifier($0)) || ($0.numberOfTouches > 0 && !held.contains($0)) }
        let waiting = held.filter { one in one !== self && one.state == .possible && one.isEnabled }
        let note = "the paper was stuck (\(misses)); in the middle: \(Self.names(odd)); waiting: \(Self.names(waiting))"
        LastSteps.note(note)
        Log.reader.error("STUCK \(note, privacy: .public)")
        for gesture in all where gesture.isEnabled {
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
    }

    /// Those of the window itself belong to the iPad. They only follow when
    /// everything else did not help.
    private func gestures(in window: UIWindow) -> [UIGestureRecognizer] {
        var found = misses > 1 ? window.gestureRecognizers ?? [] : [], views = window.subviews
        while let view = views.popLast() {
            found += view.gestureRecognizers ?? []
            views += view.subviews
        }
        return found
    }

    /// What it is and where, never what is written there.
    private static func names(_ gestures: [UIGestureRecognizer]) -> String {
        let names = gestures.prefix(12).map { gesture in
            let place = gesture.view.map { "\(type(of: $0))" } ?? "nowhere"
            return "\(type(of: gesture)) \(gesture.name ?? "") \(gesture.state.rawValue)/\(gesture.numberOfTouches) on \(place.prefix(60))"
        }
        return names.isEmpty ? "none" : names.joined(separator: "; ")
    }
}

private extension UIGestureRecognizer {
    var isInTheMiddle: Bool { state == .began || state == .changed }
}
