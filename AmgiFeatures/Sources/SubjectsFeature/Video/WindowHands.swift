//
//  WindowHands.swift
//  SubjectsFeature
//

import SwiftUI
import UIKit

/// What a hand does with a small window.
enum WindowHand {
    /// So far from where it began. `at` is the finger on the screen.
    case move(CGSize, at: CGPoint, isDone: Bool)
    case scale(CGFloat, isDone: Bool)
}

/// One finger moves the window and two change its size. A palm does neither,
/// and nothing moves while someone writes.
@MainActor
final class WindowHands: NSObject, UIGestureRecognizerDelegate {
    var onHand: ((WindowHand) -> Void)?
    var isWriting: () -> Bool = { false }
    /// So much at the lower edge belongs to something else.
    private let edge: CGFloat
    private let pan = UIPanGestureRecognizer(), pinch = UIPinchGestureRecognizer()

    init(edge: CGFloat = 0) {
        self.edge = edge
        super.init()
        pan.maximumNumberOfTouches = 1
        pan.addTarget(self, action: #selector(carry))
        pinch.addTarget(self, action: #selector(stretch))
        for hand in [pan, pinch] { hand.delegate = self }
    }

    func add(to view: UIView) { for hand in [pan, pinch] { view.addGestureRecognizer(hand) } }

    @objc private func carry() {
        // The window goes along with the finger, the screen does not.
        let way = pan.translation(in: pan.view?.window), move = CGSize(width: way.x, height: way.y), finger = pan.location(in: pan.view?.window)
        switch pan.state {
        case .began, .changed: onHand?(.move(move, at: finger, isDone: false))
        case .ended, .cancelled: onHand?(.move(move, at: finger, isDone: true))
        default: break
        }
    }

    @objc private func stretch() {
        switch pinch.state {
        case .began, .changed: onHand?(.scale(pinch.scale, isDone: false))
        case .ended, .cancelled: onHand?(.scale(pinch.scale, isDone: true))
        default: break
        }
    }

    func gestureRecognizer(_ hand: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard onHand != nil, let view = hand.view, let window = view.window, !isWriting(), !MapView.isPalm(touch) else { return false }
        // In full screen there is nothing to move.
        guard view.bounds.width < window.bounds.width - 1 || view.bounds.height < window.bounds.height - 1 else { return false }
        guard touch.location(in: view).y < view.bounds.height - edge else { return false }
        var below = touch.view
        while let next = below, next !== view {
            if next is UIControl { return false }
            below = next.superview
        }
        return true
    }

    /// The player has gestures of its own: two fingers open the full screen.
    /// It has a button for that too.
    func gestureRecognizer(_ hand: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard let view = hand.view, let inner = other.view, inner !== view, inner.isDescendant(of: view) else { return false }
        return other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer
    }
}

extension View {
    /// For the buttons in the bar of a window: a touch is for them, and the
    /// window can be held at them too. Nobody looks for the gap between two.
    func holdsWindow(isWriting: @escaping () -> Bool, onHand: ((WindowHand) -> Void)?) -> some View {
        modifier(WindowHold(isWriting: isWriting, onHand: onHand))
    }
}

private struct WindowHold: ViewModifier {
    let isWriting: () -> Bool
    let onHand: ((WindowHand) -> Void)?

    @State private var last: (way: CGSize, finger: CGPoint)?
    @GestureState private var isDown = false

    func body(content: Content) -> some View {
        content
            .highPriorityGesture(drag, including: onHand == nil ? .subviews : .all)
            // The iPad can take the finger away, and then nothing else ends it.
            .onChange(of: isDown) { if !isDown { letGo() } }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isDown) { _, isDown, _ in isDown = true }
            .onChanged { value in
                guard last != nil || !isWriting() else { return }
                last = (value.translation, value.location)
                onHand?(.move(value.translation, at: value.location, isDone: false))
            }
            .onEnded { value in
                guard last != nil else { return }
                last = (value.translation, value.location)
                letGo()
            }
    }

    private func letGo() {
        guard let end = last else { return }
        last = nil
        onHand?(.move(end.way, at: end.finger, isDone: true))
    }
}

/// An empty place to hold a window at.
struct WindowGrip: UIViewRepresentable {
    let isWriting: () -> Bool
    let onHand: (WindowHand) -> Void

    func makeCoordinator() -> WindowHands { WindowHands() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        context.coordinator.add(to: view)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.isWriting = isWriting
        context.coordinator.onHand = onHand
    }
}
