//
//  GripRecognizer.swift
//  SubjectsFeature
//

import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tells the fingers that hold a thing on the paper from those that scroll or
/// zoom the paper. It gives up as soon as they mean the paper, so nothing there
/// has to wait.
final class GripRecognizer: UIGestureRecognizer {
    /// What lies at one or two places of the view.
    var find: (([CGPoint]) -> Grip.Hold?)?
    /// Asked after a moment without a move. Without an answer another gesture
    /// can have the finger.
    var mayHold: (() -> Bool)?
    private(set) var grip: Grip?
    private var fingers: [UITouch] = []
    private var holding: Task<Void, Never>?

    /// Where the fingers are now, also after the paper moved below them.
    var usesWindowCoordinates = false
    private var places: [CGPoint] { fingers.map { $0.location(in: usesWindowCoordinates ? nil : view) } }

    /// It holds things only while the lasso is in use.
    var isPencil: Bool { fingers.contains { $0.type == .pencil } }
    /// A hand becomes wider while it comes to rest.
    var isPalm: Bool { fingers.contains(where: MapView.isPalm) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let before = fingers
        for touch in touches {
            // The hand that lies on the paper means nothing.
            if fingers.count == 2 || MapView.isPalm(touch) { ignore(touch, for: event) } else { fingers.append(touch) }
        }
        guard fingers.count > before.count else {
            // Without a finger nothing would ever end it.
            if fingers.isEmpty { state = .failed }
            return
        }
        let places = places, hold = find?(places)
        if var new = grip {
            guard let step = new.add(places, hold) else {
                for finger in fingers.dropFirst(before.count) { ignore(finger, for: event) }
                fingers = before
                return
            }
            grip = new
            take(step)
        } else if let hold {
            grip = Grip(hold, at: places)
            holding = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Grip.holdTime))
                guard !Task.isCancelled, let self else { return }
                if state == .possible, mayHold?() == false { state = .failed } else { step { $0.held() } }
            }
        } else {
            state = .failed
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { update() }

    /// Counts again, such as after the paper scrolled.
    func update() {
        guard grip != nil else { return }
        step { $0.move(to: places) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touches.contains(where: fingers.contains) else { return }
        state = state == .began || state == .changed ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touches.contains(where: fingers.contains) else { return }
        state = state == .began || state == .changed ? .cancelled : .failed
    }

    override func reset() {
        super.reset()
        holding?.cancel()
        holding = nil
        fingers = []
        grip = nil
    }

    private func step(_ change: (inout Grip) -> Grip.Step) {
        guard var new = grip else { return }
        let step = change(&new)
        grip = new
        take(step)
    }

    private func take(_ step: Grip.Step) {
        switch step {
        case .wait: break
        case .start: if state == .possible { state = .began }
        case .change: if state == .began || state == .changed { state = .changed }
        case .fail: state = state == .possible ? .failed : .cancelled
        }
    }

    /// A hand never stops the pencil.
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { !other.takesOnlyPencil }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { !other.takesOnlyPencil }
}

private extension UIGestureRecognizer {
    var takesOnlyPencil: Bool { allowedTouchTypes == [NSNumber(value: UITouch.TouchType.pencil.rawValue)] }
}
