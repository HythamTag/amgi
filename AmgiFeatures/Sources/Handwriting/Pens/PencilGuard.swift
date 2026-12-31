//
//  PencilGuard.swift
//  Handwriting
//

package import UIKit

/// Keeps the pencil for the paper. A list around it takes the pencil to scroll,
/// a sheet takes it to close, and a text field nearby takes it for words of its
/// own. Then no line comes onto the paper.
@MainActor
package final class PencilGuard: NSObject {
    private struct Taken {
        weak var gesture: UIGestureRecognizer?
        let types: [NSNumber]
    }

    private weak var paper: UIView?
    private var taken: [Taken] = []
    private var held = Set<ObjectIdentifier>()
    private static let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)

    package init(paper: UIView) {
        self.paper = paper
        super.init()
        paper.addInteraction(UIScribbleInteraction(delegate: self))
    }

    /// Everything around the paper goes on with fingers. Asking twice changes
    /// nothing.
    package func hold() {
        var place = paper?.superview
        while let view = place {
            for gesture in view.gestureRecognizers ?? [] {
                guard gesture is UIPanGestureRecognizer || gesture is UIPinchGestureRecognizer,
                      gesture.allowedTouchTypes.contains(Self.pencil)
                else { continue }
                let id = ObjectIdentifier(gesture)
                guard held.insert(id).inserted else { continue }
                taken.append(Taken(gesture: gesture, types: gesture.allowedTouchTypes))
                gesture.allowedTouchTypes = gesture.allowedTouchTypes.filter { $0 != Self.pencil }
            }
            place = view.superview
        }
    }

    /// The paper is gone, and the rest is as it was before.
    package func release() {
        for one in taken { one.gesture?.allowedTouchTypes = one.types }
        taken = []
        held = []
    }
}

extension PencilGuard: UIScribbleInteractionDelegate {
    package func scribbleInteraction(_: UIScribbleInteraction, shouldBeginAt _: CGPoint) -> Bool { false }
}
