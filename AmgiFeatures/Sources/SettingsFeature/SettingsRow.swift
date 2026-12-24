//
//  SettingsRow.swift
//  SettingsFeature
//
//  Created by Vladimir Gusev on 05.08.2026.
//

import SwiftUI
import Theme

/// Icon-tile tint for a row of the settings list. The cases name palette
/// roles rather than colours, so the tiles follow the active theme.
enum SettingsTone {
    case accent
    case info
    case review
    case learning
    case mature
    case danger
    case neutral
    case link

    func color(_ palette: Palette) -> Color {
        switch self {
        case .accent:   palette.accent
        case .info:     palette.info
        case .review:   palette.cardStateReview
        case .learning: palette.cardStateLearning
        case .mature:   palette.cardStateMature
        case .danger:   palette.cardStateRelearn
        case .neutral:  palette.textSecondary
        case .link:     palette.link
        }
    }
}

/// The tinted glyph tile in front of a settings category. It grows with the
/// text, so the row stays balanced at larger text sizes.
struct SettingsIconTile: View {
    @Environment(\.palette) private var palette
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 28

    let systemImage: String
    let tone: SettingsTone

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                tone.color(palette),
                in: RoundedRectangle(cornerRadius: AmgiRadius.small, style: .continuous)
            )
            .accessibilityHidden(true)
    }
}
