//
//  HomeGrid.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// Tiles side by side, or a list of rows where there is no room for them.
struct HomeGrid<Content: View>: View {
    let isList: Bool
    /// Of a tile, at least.
    let width: CGFloat
    /// Books are all of one size. Papers take the room there is.
    var isFixed = false
    @ViewBuilder let content: Content

    @Environment(\.palette) private var palette

    var body: some View {
        if isList {
            VStack(spacing: 0) { content }
                .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
        } else {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: width, maximum: isFixed ? width : .infinity), spacing: AmgiSpacing.xl, alignment: .topLeading)],
                alignment: .leading, spacing: AmgiSpacing.xl
            ) { content }
        }
    }
}

struct HomeRow<Icon: View>: View {
    /// Three dots take the place of the arrow.
    var hasMenu = false
    let title: String
    let detail: String
    @ViewBuilder let icon: Icon

    @Environment(\.palette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            icon
                .frame(width: HomeRowDivider.icon, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward")
                .amgiFont(.caption)
                .foregroundStyle(palette.textTertiary)
                .opacity(hasMenu ? 0 : 1)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.md)
        .frame(minHeight: 60)
        .contentShape(.rect)
    }
}

/// Begins under the words, as in a list of the system.
struct HomeRowDivider: View {
    static let icon: CGFloat = 48

    var body: some View {
        Divider().padding(.leading, AmgiSpacing.lg + Self.icon + AmgiSpacing.md)
    }
}
