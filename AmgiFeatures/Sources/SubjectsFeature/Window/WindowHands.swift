//
//  WindowHands.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UIKit

/// A one-finger move in screen coordinates. The entire window handles two fingers.
struct WindowHand {
    let way: CGSize
    let finger: CGPoint
    let isDone: Bool
}

@MainActor
final class WindowHands: NSObject, UIGestureRecognizerDelegate {
    var onHand: ((WindowHand) -> Void)?
    var isWriting: () -> Bool = { false }
    /// So much at the lower edge belongs to something else.
    private let edge: CGFloat
    private let pan = UIPanGestureRecognizer()

    init(edge: CGFloat = 0) {
        self.edge = edge
        super.init()
        pan.maximumNumberOfTouches = 1
        pan.addTarget(self, action: #selector(carry))
        pan.delegate = self
    }

    func add(to view: UIView) { view.addGestureRecognizer(pan) }

    @objc private func carry() {
        // The window goes along with the finger, the screen does not.
        let way = pan.translation(in: pan.view?.window), move = CGSize(width: way.x, height: way.y), finger = pan.location(in: pan.view?.window)
        switch pan.state {
        case .began, .changed: onHand?(.init(way: move, finger: finger, isDone: false))
        case .ended, .cancelled: onHand?(.init(way: move, finger: finger, isDone: true))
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

    /// An embedded player can also have its own drag recognizers.
    func gestureRecognizer(_ hand: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard let view = hand.view, let inner = other.view, inner !== view, inner.isDescendant(of: view) else { return false }
        return other is UIPanGestureRecognizer
    }
}

extension View {
    /// One drag recognizer for the whole bar including spaces between buttons.
    func holdsWindow(
        isWriting: @escaping () -> Bool, onHand: ((WindowHand) -> Void)?, gripID: String, showsGrip: Bool = true
    ) -> some View {
        modifier(WindowHold(isWriting: isWriting, onHand: onHand, gripID: gripID, showsGrip: showsGrip))
    }
}

private struct WindowHold: ViewModifier {
    let isWriting: () -> Bool
    let onHand: ((WindowHand) -> Void)?

    let gripID: String
    let showsGrip: Bool
    @Environment(\.palette) private var palette
    @State private var last: (way: CGSize, finger: CGPoint)?
    @GestureState private var isDown = false

    func body(content: Content) -> some View {
        content
            .background {
                palette.surface.overlay(alignment: .top) {
                    if showsGrip, onHand != nil {
                        Capsule().fill(palette.textTertiary).frame(width: 36, height: 4)
                            .padding(.top, AmgiSpacing.xs).allowsHitTesting(false)
                            .accessibilityIdentifier(gripID)
                    }
                }
            }
            .contentShape(.rect)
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
                onHand?(.init(way: value.translation, finger: value.location, isDone: false))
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
        onHand?(.init(way: end.way, finger: end.finger, isDone: true))
    }
}

/// Both fingers must begin on this panel. A single finger can still scroll, select text or use controls.
struct WindowPinch: UIGestureRecognizerRepresentable {
    let canStart: () -> Bool
    let onChange: (Grip?, Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> GripRecognizer {
        let recognizer = GripRecognizer()
        recognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        recognizer.usesWindowCoordinates = true
        recognizer.delegate = context.coordinator
        configure(recognizer)
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: GripRecognizer, context: Context) {
        configure(recognizer)
    }

    private func configure(_ recognizer: GripRecognizer) {
        recognizer.find = { points in
            guard canStart() else { return nil }
            return Grip.Hold(isChosen: true, canMove: false, takesTwo: points.count == 2, needsSpread: true)
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: GripRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChange(recognizer.grip, false)
        case .ended: onChange(recognizer.grip, true)
        case .cancelled, .failed: onChange(nil, true)
        default: break
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPinchGestureRecognizer || other is UIPanGestureRecognizer
        }
    }
}
