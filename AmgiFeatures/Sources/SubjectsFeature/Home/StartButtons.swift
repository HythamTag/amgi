//
//  StartButtons.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme

/// Everything that someone can begin. It asks for the folder when there are
/// several.
struct StartButtons: View {
    let store: FolderStore
    let onNote: () -> Void
    let onNew: (FolderStore.Wish.Kind, Subject) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            ShelfTitle(title: L("New"))
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: AmgiSpacing.xs, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 5),
                spacing: AmgiSpacing.lg
            ) {
                Button(action: onNote) { StartTile(title: L("Quick Note"), picture: .note) }
                    .accessibilityIdentifier("home.quick")
                tile(L("Add Lecture"), .lecture, "doc.badge.plus", .documents)
                tile(L("Notebook"), .notebook, NotebookKind.pages.symbol, .notebook(.pages))
                    .accessibilityLabel(NotebookKind.pages.newTitle)
                tile(L("Map"), .map, NotebookKind.map.symbol, .notebook(.map))
                    .accessibilityLabel(NotebookKind.map.newTitle)
                tile(L("Board"), .board, NotebookKind.board.symbol, .notebook(.board))
                    .accessibilityLabel(NotebookKind.board.newTitle)
            }
            .buttonStyle(.pressScale)
        }
    }

    private func tile(_ title: String, _ picture: NewThing.Kind, _ id: String, _ kind: FolderStore.Wish.Kind) -> some View {
        let label = StartTile(title: title, picture: picture)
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
        .accessibilityIdentifier("home.new.\(id)")
    }
}

/// A drawing, and below it what it is.
struct StartTile: View {
    let title: String
    let picture: NewThing.Kind

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: AmgiSpacing.sm) {
            NewThing(kind: picture)
            Text(title)
                .amgiFont(.caption)
                .foregroundStyle(palette.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, AmgiSpacing.xs)
        .frame(maxWidth: .infinity)
        .contentShape(.rect(cornerRadius: AmgiRadius.control))
        .hoverEffect(.highlight)
    }
}
