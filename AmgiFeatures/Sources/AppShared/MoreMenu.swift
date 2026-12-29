//
//  MoreMenu.swift
//  AppShared
//

package import SwiftUI
import Theme

/// Three dots at the end of a row or a tile. What a held finger or a swipe
/// offers stands here too, so nobody has to know that it can be held.
package struct MoreMenu<Items: View>: View {
    private let name: String
    private let items: Items
    @Environment(\.palette) private var palette

    /// - Parameter name: what the menu belongs to, read aloud.
    package init(for name: String, @ViewBuilder items: () -> Items) {
        self.name = name
        self.items = items()
    }

    package var body: some View {
        Menu { items } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(palette.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("More for “\(name)”"))
    }
}
