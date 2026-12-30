//
//  PanelShade.swift
//  AppShared
//

package import SwiftUI
package import UIKit

/// Lies on the paper while a small window is open. The system closes such a
/// window with the first touch beside it, but sometimes lets that touch
/// through: then the paper gets a dot and the window stays. This takes the
/// touch and closes the window in both cases.
///
/// It is no gesture: this view goes away while the finger is still down, and a
/// gesture that loses its view that way can hold up all the others.
package struct PanelShade: UIViewRepresentable {
    private let onTouch: () -> Void

    package init(onTouch: @escaping () -> Void) { self.onTouch = onTouch }

    package func makeUIView(context: Context) -> Shade { Shade() }

    package func updateUIView(_ shade: Shade, context: Context) { shade.onTouch = onTouch }

    package final class Shade: UIView {
        var onTouch: (() -> Void)?

        override package func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let onTouch else { return }
            // Not in the middle of what the screen does with this touch.
            Task { onTouch() }
        }
    }
}
