//
//  SideMenuRow.swift
//  RootFeature
//

import AppCore
import CoreGraphics
import SubjectsFeature
import SwiftUI
import Theme
import UI

/// A place in the side menu.
struct SideMenuRow: View {
    let title: String
    let symbol: String
    /// A folder is a small book in its colour.
    var book: FolderTint?
    var count = 0
    var isChosen = false
    var id: String?
    let action: () -> Void

    @Environment(\.palette) private var palette

    private static let shape = RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)

    var body: some View {
        Button(action: action) {
            HStack(spacing: AmgiSpacing.md) {
                Group {
                    if let book {
                        FolderMark(tint: book)
                    } else {
                        Image(systemName: symbol).foregroundStyle(isChosen ? palette.accent : palette.textSecondary)
                    }
                }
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
            .background {
                if isChosen {
                    Self.shape.fill(palette.surfaceElevated).amgiChromeShadow(Self.shape, radius: 3, y: 1, opacity: 0.1)
                }
            }
            .contentShape(.rect(cornerRadius: AmgiRadius.control))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(id ?? "menu.\(title)")
    }
}
