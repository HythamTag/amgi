//
//  DeckCards.swift
//  BrowseFeature
//

package import AnkiKit
package import SwiftUI
import Theme

/// The cards that lie directly in a deck, as a section for the deck's page.
/// They look and work as in All Cards.
package struct DeckCards: View {
    private let deck: DeckInfo
    @Binding private var opened: NoteID?
    @State private var model: BrowseModel

    @Environment(\.palette) private var palette

    /// - Parameter opened: the card a tap asks to see. Show it with
    ///   `CardPage`.
    package init(deck: DeckInfo, opened: Binding<NoteID?>) {
        self.deck = deck
        _opened = opened
        _model = State(initialValue: BrowseModel(directlyIn: deck))
    }

    package var body: some View {
        Section {
            ForEach(model.noteIDs, id: \.self) { id in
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
            }
        } header: {
            HStack {
                Text("Cards", bundle: .module)
                Spacer()
                if model.revision > 0 { Text(model.noteIDs.count, format: .number) }
            }
            // On the header, because a section hands its modifiers to each row.
            .task(id: model.generation) { await model.loadContext() }
            .task(id: model.searchKey) { await model.performSearch() }
        }
    }
}

/// One card on a page of its own, with everything that can be done with it.
package struct CardPage: View {
    private let id: NoteID
    @State private var model: BrowseModel
    @State private var destination: BrowseDestination?

    package init(id: NoteID, deck: DeckInfo) {
        self.id = id
        _model = State(initialValue: BrowseModel(directlyIn: deck))
    }

    /// A card from anywhere.
    package init(id: NoteID) {
        self.id = id
        _model = State(initialValue: BrowseModel())
    }

    package var body: some View {
        CardDetail(model: model, id: id) { destination = $0 }
            .navigationTitle(L("Card"))
            .navigationBarTitleDisplayMode(.inline)
            .modifier(BrowsePresentations(model: model, destination: $destination))
            .task(id: model.generation) { await model.loadContext() }
            .task(id: model.searchKey) { await model.performSearch() }
    }
}
