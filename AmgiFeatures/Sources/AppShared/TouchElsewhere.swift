//
//  TouchElsewhere.swift
//  AppShared
//

package import SwiftUI
package import UIKit

/// Notices the first touch beside a panel, and takes nothing away from it: the
/// line that closes the panel is on the paper already.
///
/// A popover of the system cannot do that. It takes that touch for itself, and
/// until its last movement is over, about two seconds, every touch after it.
@MainActor
package final class TouchElsewhere {
    /// The panel, and the bar it belongs to.
    private let places = NSHashTable<UIView>.weakObjects()
    private var watch: Watch?

    package init() {}

    package func add(_ place: UIView) { places.add(place) }

    /// How high a panel above the bar can be: up to the edge of the screen, or
    /// of the sheet or side panel that the bar is in.
    package var roomAbove: CGFloat {
        guard let bar = places.allObjects.compactMap({ $0 as? TouchPlace.Place }).first(where: { $0.onTouch == nil && $0.window != nil }) else { return .infinity }
        var room = CGFloat.infinity, place = bar.superview
        while let view = place {
            // What only wraps the bar itself is no edge.
            if view.bounds.height > bar.bounds.height * 2, view.clipsToBounds || view.next is UIViewController {
                room = min(room, bar.convert(bar.bounds, to: view).minY - view.bounds.minY - view.safeAreaInsets.top)
            }
            place = view.superview
        }
        return room
    }

    /// While the panel is open.
    package func begin(in window: UIWindow, onTouch: @escaping () -> Void) {
        end()
        let new = Watch(target: nil, action: nil)
        new.isElsewhere = { [weak self] in self?.isElsewhere($0) == true }
        new.onTouch = onTouch
        window.addGestureRecognizer(new)
        watch = new
    }

    package func end() {
        if let watch { watch.view?.removeGestureRecognizer(watch) }
        watch = nil
    }

    /// - Parameter touch: its place in the window.
    package func isElsewhere(_ touch: CGPoint) -> Bool {
        !places.allObjects.contains { $0.window != nil && $0.convert($0.bounds, to: nil).contains(touch) }
    }

    /// It never recognizes anything, so nothing waits for it.
    private final class Watch: UIGestureRecognizer {
        var isElsewhere: ((CGPoint) -> Bool)?
        var onTouch: (() -> Void)?

        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            let isBeside = touches.contains { isElsewhere?($0.location(in: nil)) == true }
            state = .failed
            // The line comes first, and the screen after it.
            if isBeside { Task { onTouch?() } }
        }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
}

/// Lies behind the panel, or behind its bar, and knows where that is.
package struct TouchPlace: UIViewRepresentable {
    private let touches: TouchElsewhere
    private let onTouch: (() -> Void)?

    /// - Parameter onTouch: the panel is closed then. `nil` for the bar.
    package init(_ touches: TouchElsewhere, onTouch: (() -> Void)? = nil) {
        self.touches = touches
        self.onTouch = onTouch
    }

    package func makeUIView(context: Context) -> Place {
        let place = Place()
        place.isUserInteractionEnabled = false
        place.touches = touches
        place.onTouch = onTouch
        touches.add(place)
        return place
    }

    package func updateUIView(_: Place, context: Context) {}

    package final class Place: UIView {
        weak var touches: TouchElsewhere?
        var onTouch: (() -> Void)?

        override package func didMoveToWindow() {
            super.didMoveToWindow()
            guard let onTouch else { return }
            if let window { touches?.begin(in: window, onTouch: onTouch) } else { touches?.end() }
        }
    }
}
