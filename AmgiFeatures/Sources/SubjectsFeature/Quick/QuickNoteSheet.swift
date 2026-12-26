//
//  QuickNoteSheet.swift
//  SubjectsFeature
//

import AnkiKit
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// Empty paper, right away. Where it goes stands below and can wait.
struct QuickNoteSheet: View {
    @State private var model: QuickNoteModel
    private let store: FolderStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var cardMaker: CardMakerModel?

    init(store: FolderStore) {
        self.store = store
        _model = State(initialValue: QuickNoteModel(store: store))
    }

    var body: some View {
        NavigationStack {
            PaperCanvas(drawing: PKDrawing(), tools: model.tools, width: PaperLayout.pageWidth) { [model] in model.write($0) }
                .ignoresSafeArea(edges: .bottom)
                .penBar(model.tools)
                .safeAreaInset(edge: .top, spacing: 0) { goesTo }
                .navigationTitle(L("Quick Note"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L("Make a Card"), systemImage: "rectangle.stack.badge.plus") {
                            cardMaker = CardMakerModel(deckID: deck, ink: model.ink)
                        }
                        .labelStyle(.titleAndIcon)
                        .disabled(model.isEmpty)
                        .accessibilityIdentifier("quick.card")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Done")) { if model.finish() { dismiss() } }
                            .accessibilityIdentifier("quick.done")
                    }
                }
        }
        .presentationSizing(.page)
        // Only "Done" knows where it goes, and a stroke near the edge is no swipe.
        .interactiveDismissDisabled(model.document != nil)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.save() }
        }
        .sheet(item: $cardMaker) { CardMakerSheet(model: $0, tools: model.tools) { _ in } }
        .subjectError($model.error)
    }

    private var deck: DeckID? {
        model.folder.flatMap { store.settings[$0]?.deckID }.map { DeckID($0) }
    }

    private var goesTo: some View {
        HStack(spacing: AmgiSpacing.md) {
            Text("Goes to", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            Menu {
                Picker(L("Goes to"), selection: $model.folder) {
                    Label(L("Not Sorted"), systemImage: "tray").tag(Subject.ID?.none)
                    ForEach(store.subjects) { Label($0.name, systemImage: "folder").tag(Optional($0.id)) }
                }
            } label: {
                Label(model.folder ?? L("Not Sorted"), systemImage: model.folder == nil ? "tray" : "folder")
                    .amgiFont(.bodyEmphasis)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .accessibilityIdentifier("quick.folder")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .background(palette.surface)
        .overlay(alignment: .bottom) { Divider() }
    }
}
