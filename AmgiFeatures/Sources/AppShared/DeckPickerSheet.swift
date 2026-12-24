//
//  DeckPickerSheet.swift
//  AppShared
//

import AnkiClients
public import AnkiKit
import Dependencies
import Foundation
public import SwiftUI
import Theme
import UI

/// Picks the deck cards should move to. Filtered decks are not offered: they
/// only borrow cards.
public struct DeckPickerSheet: View {
    private let title: String
    private let onPick: (DeckInfo) -> Void

    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var decks: [DeckInfo] = []
    @State private var searchText = ""

    public init(title: String, onPick: @escaping (DeckInfo) -> Void) {
        self.title = title
        self.onPick = onPick
    }

    public var body: some View {
        NavigationStack {
            List {
                ForEach(matches) { deck in
                    Button {
                        onPick(deck)
                        dismiss()
                    } label: {
                        Text(deck.name.replacingOccurrences(of: "::", with: " › "))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .groupedRows()
            }
            .groupedPage()
            .overlay {
                if matches.isEmpty, !searchText.isEmpty { ContentUnavailableView.search(text: searchText) }
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
        .task { decks = ((try? await deckClient.fetchAll()) ?? []).filter { !$0.isFiltered } }
    }

    private var matches: [DeckInfo] {
        searchText.isEmpty ? decks : decks.filter { $0.name.localizedStandardContains(searchText) }
    }
}
