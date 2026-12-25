//
//  Chip.swift
//  BrowseFeature
//

import SwiftUI
import Theme

/// One choice in a row of a few.
struct Chip: View {
    let title: String
    var count: Int?
    let isOn: Bool
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: AmgiSpacing.xs) {
                Text(title).amgiFont(.captionBold)
                if let count { Text(count, format: .number).amgiFont(.micro, .monospacedDigits) }
            }
            .foregroundStyle(isOn ? palette.onAccent : palette.textPrimary)
            .padding(.horizontal, AmgiSpacing.md)
            .frame(minHeight: 36)
            .background(isOn ? palette.accentFill : palette.surface, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
