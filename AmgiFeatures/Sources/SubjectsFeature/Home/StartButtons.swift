//
//  StartButtons.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// Everything that someone can begin, in words. It asks for the folder when
/// there are several.
struct StartButtons: View {
    let store: FolderStore
    let isWide: Bool
    let onNote: () -> Void
    let onNew: (FolderStore.Wish.Kind, Subject) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // All in one row, or two rows without a hole in the middle.
        let count = typeSize.isAccessibilitySize ? 2 : isWide ? 5 : 3
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AmgiSpacing.md), count: count), spacing: AmgiSpacing.md) {
            Button(action: onNote) { StartTile(title: L("Quick Note"), symbol: "square.and.pencil", tint: FolderTint.orange) }
                .accessibilityIdentifier("home.quick")
            tile(L("Add Lecture"), "doc.badge.plus", .red, .documents)
            tile(NotebookKind.pages.newTitle, NotebookKind.pages.symbol, .blue, .notebook(.pages))
            tile(NotebookKind.map.newTitle, NotebookKind.map.symbol, .green, .notebook(.map))
            tile(NotebookKind.board.newTitle, NotebookKind.board.symbol, .purple, .notebook(.board))
        }
        .buttonStyle(.plain)
    }

    private func tile(_ title: String, _ symbol: String, _ tint: FolderTint, _ kind: FolderStore.Wish.Kind) -> some View {
        let label = StartTile(title: title, symbol: symbol, tint: tint)
        return Group {
            if store.active.count > 1 {
                Menu {
                    Section(L("In Which Folder?")) {
                        ForEach(store.active) { subject in
                            Button(subject.name, systemImage: "folder") { onNew(kind, subject) }
                                .accessibilityIdentifier("home.in.\(subject.name)")
                        }
                    }
                } label: {
                    label
                }
            } else {
                // Without a folder this makes the first one.
                Button { if let only = store.active.first { onNew(kind, only) } else { store.startNew() } } label: { label }
            }
        }
        .accessibilityIdentifier("home.new.\(symbol)")
    }
}

private struct StartTile: View {
    let title: String
    let symbol: String
    let tint: FolderTint

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            Image(systemName: symbol)
                .amgiFont(.sectionHeading)
                .foregroundStyle(tint.color(in: scheme))
                .accessibilityHidden(true)
            Text(title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, AmgiSpacing.xs)
        .frame(maxWidth: .infinity, minHeight: 92)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.inset))
        .contentShape(.rect(cornerRadius: AmgiRadius.inset))
        .hoverEffect(.highlight)
    }
}
