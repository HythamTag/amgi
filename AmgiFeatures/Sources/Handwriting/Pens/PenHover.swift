//
//  PenHover.swift
//  Handwriting
//

import UIKit

/// Hears when a pencil moves just above the paper. Not every iPad can tell,
/// and then the wait after the last line has to be enough.
@MainActor
final class PenHover: NSObject {
    private let onMove: @MainActor () -> Void
    private var last = CGPoint.zero
    /// A hand is never quite still.
    private static let tremble: CGFloat = 2

    init(onMove: @escaping @MainActor () -> Void) { self.onMove = onMove }

    /// Asking twice for the same paper changes nothing.
    func watch(_ paper: UIView) {
        guard paper.gestureRecognizers?.contains(where: { $0 is Recognizer }) != true else { return }
        let recognizer = Recognizer(target: self, action: #selector(moved(_:)))
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        paper.addGestureRecognizer(recognizer)
    }

    @objc private func moved(_ recognizer: UIHoverGestureRecognizer) {
        // The pointer of a mouse has no height above the paper.
        guard recognizer.state == .began || recognizer.state == .changed, recognizer.zOffset > 0 else { return }
        let place = recognizer.location(in: nil)
        guard hypot(place.x - last.x, place.y - last.y) >= Self.tremble else { return }
        last = place
        onMove()
    }

    private final class Recognizer: UIHoverGestureRecognizer {}
}

extension PenHover: UIGestureRecognizerDelegate {
    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
}
