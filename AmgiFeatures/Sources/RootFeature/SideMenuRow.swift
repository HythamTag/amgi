//
//  SideMenuRow.swift
//  RootFeature
//

import AppCore
import CoreGraphics
import SwiftUI
import Theme

/// A place in the side menu.
struct SideMenuRow: View {
    let title: String
    let symbol: String
    var tint: Color?
    var count = 0
    var isChosen = false
    var id: String?
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: symbol)
                    .foregroundStyle(tint ?? palette.accent)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(title)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if count > 0 {
                    Text(count, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .amgiFont(isChosen ? .bodyEmphasis : .body)
            .padding(.horizontal, AmgiSpacing.md)
            .padding(.vertical, AmgiSpacing.xs)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isChosen ? palette.accentSoft : .clear, in: .rect(cornerRadius: AmgiRadius.control))
            .contentShape(.rect(cornerRadius: AmgiRadius.control))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(id ?? "menu.\(title)")
    }
}
