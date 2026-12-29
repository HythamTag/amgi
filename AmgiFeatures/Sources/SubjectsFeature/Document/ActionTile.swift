//
//  ActionTile.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// What people want most, large enough to hit without looking for it.
struct ActionTile: View {
    private let title: String
    private let symbol: String
    private let action: () -> Void

    @Environment(\.palette) private var palette

    init(_ title: String, _ symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: AmgiSpacing.xs) {
                Image(systemName: symbol).foregroundStyle(palette.accent).accessibilityHidden(true)
                Text(title).amgiFont(.caption).foregroundStyle(palette.textPrimary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, AmgiSpacing.xs)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(palette.accent.opacity(0.1), in: .rect(cornerRadius: AmgiRadius.small))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
