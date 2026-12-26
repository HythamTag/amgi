//
//  ShelfTitle.swift
//  AppShared
//

package import SwiftUI
import Theme

/// The name of a part of a page, and what else can be done there.
package struct ShelfTitle<More: View>: View {
    private let title: String
    private let more: More

    @Environment(\.palette) private var palette

    package init(title: String, @ViewBuilder more: () -> More) {
        self.title = title
        self.more = more()
    }

    package var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .amgiFont(.serifHeading)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: AmgiSpacing.sm)
            more
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.accent)
        }
        .frame(minHeight: 44)
    }
}

extension ShelfTitle where More == EmptyView {
    package init(title: String) { self.init(title: title) { EmptyView() } }
}
