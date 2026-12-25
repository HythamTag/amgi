//
//  StudyButton.swift
//  DecksFeature
//

import SwiftUI
import Theme

/// The one prominent button of a page.
struct StudyButton: View {
    @Environment(\.palette) private var palette
    let title: String
    var systemImage = "play.fill"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.onAccent)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(palette.accentFill)
        .controlSize(.large)
    }
}
