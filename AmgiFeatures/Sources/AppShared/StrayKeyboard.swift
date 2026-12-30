//
//  StrayKeyboard.swift
//  AppShared
//

import AppCore
import OSLog
package import PencilKit
package import UIKit

/// A view that takes keys as shortcuts, but no letters.
package protocol TakesNoLetters: UIView {}

extension PKCanvasView: TakesNoLetters {}

/// With a menu a keyboard can come up for a view that takes no letters, or for
/// a field that is long gone. Then it covers half of the page.
@MainActor
package enum StrayKeyboard {
    private static var token: (any NSObjectProtocol)?
    private static var lastTime = Date.distantPast

    /// Closes every keyboard that has nowhere to type.
    package static func watch() {
        guard token == nil else { return }
        let isOwn = UIResponder.keyboardIsLocalUserInfoKey
        token = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
        ) { note in
            // One that belongs to another app beside this one is not ours.
            guard note.userInfo?[isOwn] as? Bool != false else { return }
            Task { @MainActor in
                // A field that opens it is ready by then.
                try? await Task.sleep(for: .milliseconds(120))
                closeIfStray()
            }
        }
    }

    private static func closeIfStray() {
        // One time is enough: this makes a keyboard come and go as well.
        guard Date.now.timeIntervalSince(lastTime) > 1, isStray(UIResponder.first), let window = UIApplication.shared.openWindow else { return }
        lastTime = .now
        Log.browse.error("A keyboard without a field was closed")
        // It goes with the next field that has it.
        let field = UITextField()
        field.inputView = UIView()
        window.addSubview(field)
        field.becomeFirstResponder()
        field.resignFirstResponder()
        field.removeFromSuperview()
    }

    private static func isStray(_ first: UIResponder?) -> Bool {
        guard let first else { return true }
        return first is any TakesNoLetters || isMenu(first)
    }

    fileprivate static func isMenu(_ responder: UIResponder) -> Bool {
        String(describing: type(of: responder)).contains("ContextMenu")
    }
}

extension UIWindow {
    /// While a menu closes, a field that takes the keyboard loses it again,
    /// or it gets it back much later.
    package func menuIsGone() async {
        for _ in 0..<20 {
            var top = rootViewController
            while let next = top?.presentedViewController { top = next }
            guard let top, StrayKeyboard.isMenu(top) else { return }
            try? await Task.sleep(for: .milliseconds(40))
        }
    }
}

extension UIView {
    /// A delayed tap from PencilKit can take the keyboard from an editor
    /// that opened from the same tap. Check after UIKit has moved focus.
    package func resumeEditing(afterFocusMovedTo canvas: PKCanvasView) -> Bool {
        guard let window, window.isKeyWindow, canvas.window === window, canvas.holdsKeyboard else { return false }
        return becomeFirstResponder()
    }

    /// Takes it off the screen. Whoever types in it loses the keyboard a moment
    /// later: in the middle of an update of the screen the whole app would stop.
    package func leaveQuietly() {
        guard holdsKeyboard else { return removeFromSuperview() }
        isHidden = true
        Task {
            endEditing(true)
            removeFromSuperview()
        }
    }

    private var holdsKeyboard: Bool { isFirstResponder || subviews.contains(where: \.holdsKeyboard) }
}

extension UIApplication {
    fileprivate var openWindow: UIWindow? {
        connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }
}

extension UIResponder {
    private static weak var found: UIResponder?

    /// Who gets the keys now.
    fileprivate static var first: UIResponder? {
        found = nil
        UIApplication.shared.sendAction(#selector(noteAsFirst), to: nil, from: nil, for: nil)
        return found
    }

    @objc private func noteAsFirst() { UIResponder.found = self }
}
