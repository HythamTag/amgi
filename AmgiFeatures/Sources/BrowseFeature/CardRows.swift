//
//  CardRows.swift
//  BrowseFeature
//

package import AnkiKit
import AppShared
package import SwiftUI
import Theme

/// A few cards that are known already, such as those of a slide. They look as
/// in All Cards.
package struct CardRows: View {
    private struct Key: Equatable {
        let ids: [NoteID]
        let generation: Int
    }

    private let ids: [NoteID]
    private let removeTitle: String?
    private let onRemove: (NoteID) -> Void
    @Binding private var opened: NoteID?
    @State private var model = BrowseModel()

    @Environment(\.palette) private var palette

    /// - Parameters:
    ///   - opened: the card a tap asks to see. Show it with `CardPage`.
    ///   - removeTitle: what `onRemove` does. The card itself stays. `nil` where
    ///     nothing can be removed.
    package init(ids: [NoteID], opened: Binding<NoteID?>, removeTitle: String? = nil, onRemove: @escaping (NoteID) -> Void = { _ in }) {
        self.ids = ids
        self.removeTitle = removeTitle
        self.onRemove = onRemove
        _opened = opened
    }

    package var body: some View {
        ForEach(ids, id: \.self) { id in
            HStack(spacing: 0) {
                Button { opened = id } label: {
                    HStack {
                        BrowseNoteRow(model: model, id: id)
                        Image(systemName: "chevron.forward")
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textTertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if removeTitle != nil { MoreMenu(for: model.cachedSummary(for: id)?.title ?? L("Card")) { removeButton(id) } }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) { removeButton(id) }
            .contextMenu { removeButton(id) }
            // A list hands the modifiers of all rows to each one, so the first
            // one loads for the others.
            .task(id: Key(ids: ids, generation: model.generation)) {
                if id == ids.first { await model.show(ids) }
            }
        }
    }

    @ViewBuilder
    private func removeButton(_ id: NoteID) -> some View {
        if let removeTitle { Button(removeTitle, systemImage: "minus.circle") { onRemove(id) } }
    }
}
