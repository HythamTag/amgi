//
//  BarLabel.swift
//  AppShared
//

package import SwiftUI
import Theme

/// A button of the bar at the top with its name, where there is room for it.
/// The bar shows only the symbol of a usual label, and not every symbol is
/// known to all.
package struct BarLabel: View {
    private let title: String
    private let symbol: String
    private let isAlwaysNamed: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// - Parameter isAlwaysNamed: in a bar with room on every screen. A sheet
    ///   counts as narrow, also on a large iPad.
    package init(_ title: String, systemImage symbol: String, isAlwaysNamed: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.isAlwaysNamed = isAlwaysNamed
    }

    package var body: some View {
        if sizeClass == .compact, !isAlwaysNamed {
            Label(title, systemImage: symbol)
        } else {
            HStack(spacing: AmgiSpacing.xs) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title)
            }
        }
    }
}
