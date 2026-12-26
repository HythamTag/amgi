//
//  MapCardsSheet.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Foundation
import SwiftUI
import Theme
import UI

/// Which boxes become cards, and in which deck.
struct MapCardsSheet: View {
    /// What to make cards of. A new wish is a new sheet.
    struct Wish: Identifiable {
        let id = UUID()
        /// `nil` for the whole map.
        var boxes: Set<UUID>?
    }

    @State private var model: MapCardsModel
    private let onSaved: ([UUID: SavedCard], String) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var picksDeck = false

    init(_ drafts: [MapDraft], deckID: DeckID?, folder: URL, onSaved: @escaping ([UUID: SavedCard], String) -> Void) {
        _model = State(initialValue: MapCardsModel(drafts, deckID: deckID, folder: folder))
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            List {
                deckSection
                section(model.boxes, title: L("What Is in the Box"), footer: L("The name is the question. A box without a name asks with the name of the box above it."))
                section(model.lists, title: L("What Belongs to It"), footer: L("The answer is the names of the boxes below it."))
            }
            .groupedPage()
            .overlay {
                if model.boxes.isEmpty, model.lists.isEmpty {
                    ContentUnavailableView(
                        L("No Box to Make a Card Of"), systemImage: "rectangle.on.rectangle.slash",
                        description: Text("A box needs something in it, and a name in it or above it. Boxes that have a card are not here.", bundle: .module)
                    )
                }
            }
            .navigationTitle(L("Make Cards"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { close() } }
            }
            .safeAreaInset(edge: .bottom) { makeButton }
        }
        .interactiveDismissDisabled(model.isSaving || !model.saved.isEmpty)
        .task { await model.load() }
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Add Cards To")) { model.deck = $0 }
        }
        .subjectError($model.error)
    }

    @ViewBuilder
    private var deckSection: some View {
        if !(model.boxes.isEmpty && model.lists.isEmpty) {
            Section {
                Button { picksDeck = true } label: {
                    LabeledContent(L("Deck")) {
                        Text(model.deck?.name.replacingOccurrences(of: "::", with: " › ") ?? L("Choose…"))
                    }
                    .foregroundStyle(palette.textPrimary)
                }
                .accessibilityIdentifier("map.cards.deck")
            }
            .groupedRows()
        }
    }

    @ViewBuilder
    private func section(_ drafts: [MapDraft], title: String, footer: String) -> some View {
        if !drafts.isEmpty {
            Section {
                ForEach(drafts) { row($0) }
            } header: {
                Text(title)
            } footer: {
                Text(footer)
            }
            .groupedRows()
        }
    }

    private func row(_ draft: MapDraft) -> some View {
        let isPicked = model.picked.contains(draft.id)
        return Button { model.toggle(draft.id) } label: {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isPicked ? palette.accent : palette.textSecondary)
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(draft.question.isEmpty ? L("Written by hand") : draft.question)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(2)
                    Text(draft.shownWords.isEmpty ? L("Picture") : draft.shownWords)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.saved[draft.id] != nil)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("map.cards.row")
    }

    @ViewBuilder
    private var makeButton: some View {
        if !(model.boxes.isEmpty && model.lists.isEmpty) {
            Button { Task { await save() } } label: {
                Text("Make \(model.count) Cards", bundle: .module).frame(maxWidth: .infinity)
            }
            .buttonStyle(AmgiPrimaryButtonStyle())
            .disabled(!model.canSave)
            .padding(AmgiSpacing.lg)
            .background(palette.background)
            .accessibilityIdentifier("map.cards.make")
        }
    }

    private func save() async {
        if await model.save() { close() }
    }

    /// Cards that were made before something went wrong belong to their boxes too.
    private func close() {
        if !model.saved.isEmpty { onSaved(model.saved, model.deck?.title ?? "") }
        dismiss()
    }
}
