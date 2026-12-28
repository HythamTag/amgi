//
//  StillTap.swift
//  SubjectsFeature
//

import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A tap of a finger that stays where it is. The one of the system also takes
/// a short line for a tap, and then the keyboard comes while someone writes.
final class StillTap: UITapGestureRecognizer {
    /// Points on the screen, however large the page is shown.
    static let room: CGFloat = 10

    private var start: CGPoint?

    static func isStill(from start: CGPoint, to place: CGPoint) -> Bool {
        hypot(place.x - start.x, place.y - start.y) <= room
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if start == nil { start = touches.first?.location(in: nil) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let start, let place = touches.first?.location(in: nil), !Self.isStill(from: start, to: place) else { return }
        state = .failed
    }

    override func reset() {
        super.reset()
        start = nil
    }
}
