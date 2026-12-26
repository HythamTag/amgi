//
//  StudyButton.swift
//  DecksFeature
//

import SwiftUI
import Theme

/// The one prominent button of a page.
struct StudyButton: View {
    let title: String
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            Text(title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.onAccent)
                .lineLimit(1)
                .padding(.horizontal, AmgiSpacing.xl)
                .frame(minHeight: 48)
                .background(palette.accentFill, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.pressScale)
    }
}
