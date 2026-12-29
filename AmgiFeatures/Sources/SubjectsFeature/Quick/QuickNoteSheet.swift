//
//  QuickNoteSheet.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// Paper to write on, right away. What kind it is and where it goes stands
/// above, and nobody has to choose.
struct QuickNoteSheet: View {
    @State private var model: QuickNoteModel
    private let store: FolderStore
    /// A board or a map needs the whole screen.
    private let onOpen: (DocumentModel) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var cardMaker: CardMakerModel?

    init(store: FolderStore, onOpen: @escaping (DocumentModel) -> Void) {
        self.store = store
        self.onOpen = onOpen
        _model = State(initialValue: QuickNoteModel(store: store))
    }

    var body: some View {
        NavigationStack {
            PaperCanvas(drawing: PKDrawing(), tools: model.tools, width: PaperLayout.pageWidth, paper: model.paper) { [model] in model.write($0) }
                .ignoresSafeArea(edges: .bottom)
                .penBar(model.tools)
                .safeAreaInset(edge: .top, spacing: 0) { choices }
                .navigationTitle(L("Quick Note"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { cardMaker = CardMakerModel(deckID: deck, ink: model.ink) } label: {
                            BarLabel(L("New Card…"), systemImage: "rectangle.stack.badge.plus", isAlwaysNamed: true)
                        }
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

    private var choices: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.xl) {
                kinds
                papers
                Spacer(minLength: 0)
                goesTo
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                kinds
                HStack(spacing: AmgiSpacing.lg) {
                    papers
                    Spacer(minLength: 0)
                }
                goesTo
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surface)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// What is written stays on its page, so then there is nothing to choose.
    @ViewBuilder private var kinds: some View {
        if model.isEmpty {
            HStack(spacing: AmgiSpacing.xs) {
                ForEach(NotebookKind.allCases) { kind in
                    Button {
                        guard kind != .pages, let new = model.open(kind) else { return }
                        onOpen(new)
                        dismiss()
                    } label: {
                        Label(kind.quickTitle, systemImage: kind.quickSymbol)
                            .amgiFont(kind == .pages ? .bodyEmphasis : .body)
                            .foregroundStyle(kind == .pages ? palette.accent : palette.textPrimary)
                            .lineLimit(1)
                            .padding(.horizontal, AmgiSpacing.md)
                            .frame(minHeight: 44)
                            .background(kind == .pages ? palette.accent.opacity(0.12) : .clear, in: .capsule)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(kind == .pages ? .isSelected : [])
                    .accessibilityIdentifier("quick.kind.\(kind)")
                }
            }
            .fixedSize()
        }
    }

    private var papers: some View {
        HStack(spacing: AmgiSpacing.sm) {
            ForEach([PaperPattern.empty, .lines, .squares, .dots]) { pattern in
                PaperTile(title: pattern.label, isChosen: model.paper.pattern == pattern, height: 32) {
                    model.choose(pattern)
                } picture: {
                    PaperPreview(paper: shown(pattern), part: 0.22)
                }
                .frame(width: 60)
                .accessibilityIdentifier("quick.paper.\(pattern.rawValue)")
            }
        }
    }

    private func shown(_ pattern: PaperPattern) -> Paper {
        var paper = model.paper
        paper.choose(pattern)
        return paper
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
        }
        .fixedSize()
    }
}

private extension NotebookKind {
    var quickTitle: String {
        switch self {
        case .pages: L("Page")
        case .board: L("Board")
        case .map: L("Mind Map")
        }
    }

    var quickSymbol: String { self == .pages ? "doc" : symbol }
}
