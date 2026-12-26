//
//  PanelCloseButton.swift
//  AppShared
//

package import SwiftUI
import Theme

/// Closes a panel beside or above a page. It looks the same everywhere and
/// stands at the end of the panel's bar, so nobody has to look for it. What
/// fills the screen has its cross at the start of the bar at the top instead.
package struct PanelCloseButton: View {
    private let title: String
    private let action: () -> Void
    @Environment(\.palette) private var palette

    /// - Parameter title: read aloud, such as "Close Video".
    package init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    package var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .frame(width: 30, height: 30)
                .background(palette.textPrimary.opacity(0.07), in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.pressScale)
        .accessibilityLabel(title)
    }
}
