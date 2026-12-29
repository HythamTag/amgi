//
//  PageCardsView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import BrowseFeature
import SwiftUI
import Theme
import UI

/// The cards of one page: to look at, to study, and to add one.
struct PageCardsView: View {
    let model: DocumentModel
    let cards: DocumentCards
    let page: Int
    let onAdd: () -> Void
    /// `nil` where a round can't start, such as while studying.
    let onStudy: ((DeckID) -> Void)?

    @State private var opened: NoteID?
    @State private var isStarting = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var linked: [NoteID] { cards.linked(to: page, in: model) }
    private var guesses: [SlideCard] { cards.guesses[page] ?? [] }

    /// Two cards need no window for ten. A card that is open needs all of it.
    private var height: CGFloat {
        guard opened == nil else { return Self.tallest }
        let rows = linked.isEmpty ? 2 : linked.count + 1, bars: CGFloat = 100, button: CGFloat = linked.isEmpty || onStudy == nil ? 0 : 84
        return min(bars + CGFloat(rows) * 58 + button + (guesses.isEmpty ? 0 : 110 + CGFloat(guesses.count) * 58), Self.tallest)
    }

    private static let tallest: CGFloat = 560

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CardRows(ids: linked, opened: $opened, removeTitle: model.map == nil ? L("Take Off This Page") : L("Take Off the Map")) { note in
                        Task { await cards.takeOff(note, page: page, in: model) }
                    }
                    if linked.isEmpty {
                        Text("No cards yet", bundle: .module)
                            .foregroundStyle(palette.textSecondary)
                    }
                    Button(L("New Card…"), systemImage: "plus") {
                        dismiss()
                        onAdd()
                    }
                    .accessibilityIdentifier("slide.cards.add")
                }
                .groupedRows()
                if !guesses.isEmpty { guessSection }
            }
            .groupedPage()
            .navigationTitle(model.cardsTitle(page: page))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if let onStudy, !linked.isEmpty { studyButton(onStudy) }
            }
            .navigationDestination(item: $opened) { CardPage(id: $0) }
        }
        .frame(minWidth: 340, idealWidth: 420, minHeight: 200, idealHeight: height)
        .presentationDetents([.medium, .large])
        .task { await cards.guess(for: model) }
    }

    private func studyButton(_ onStudy: @escaping (DeckID) -> Void) -> some View {
        Button {
            isStarting = true
            Task {
                let deck = await cards.study(linked)
                isStarting = false
                guard let deck else { return }
                dismiss()
                onStudy(deck)
            }
        } label: {
            Text(linked.count == 1 ? L("Study This Card") : L("Study These \(linked.count)"))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(AmgiPrimaryButtonStyle())
        .disabled(isStarting)
        .padding(AmgiSpacing.lg)
        .accessibilityIdentifier("slide.cards.study")
    }

    private func refuseButton(_ card: NoteID) -> some View {
        Button(L("Belongs to No Slide"), systemImage: "minus.circle") { Task { await cards.link(card, to: nil, in: model) } }
    }

    private var guessSection: some View {
        Section {
            ForEach(guesses) { card in
                HStack(spacing: AmgiSpacing.md) {
                    Text(card.shownQuestion)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button(L("Link")) { Task { await cards.link(card.id, to: page, in: model) } }
                        .buttonStyle(.bordered)
                        .accessibilityLabel(L("Link \(card.shownQuestion)"))
                    MoreMenu(for: card.shownQuestion) { refuseButton(card.id) }
                }
                .contextMenu { refuseButton(card.id) }
            }
        } header: {
            Text("Maybe Also", bundle: .module)
        } footer: {
            Text("Their words fit this page best. Link the ones that are right.", bundle: .module)
        }
        .groupedRows()
    }
}
