//
//  PanelShade.swift
//  AppShared
//

package import SwiftUI

/// Lies on the paper while a small window is open. The system closes such a
/// window with the first touch beside it, but sometimes lets that touch
/// through: then the paper gets a dot and the window stays. This takes the
/// touch and closes the window in both cases.
package struct PanelShade: View {
    private let onTouch: () -> Void

    package init(onTouch: @escaping () -> Void) { self.onTouch = onTouch }

    package var body: some View {
        Color.clear
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in onTouch() })
            .accessibilityHidden(true)
    }
}

package extension View {
    /// For a bar whose buttons open small windows: everything around the bar
    /// closes them, and the bar itself can still be used.
    func closesPanel(_ isOpen: Bool, onTouch: @escaping () -> Void) -> some View {
        background {
            // Larger than any screen, wherever the bar is.
            if isOpen { PanelShade(onTouch: onTouch).frame(width: 6000, height: 6000) }
        }
    }
}
