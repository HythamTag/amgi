//
//  StatsDeckPicker.swift
//  StatsFeature
//

import AnkiKit
import SwiftUI
import Theme

/// Every deck of the collection, with its subdecks, to narrow the statistics.
struct StatsDeckPicker: View {
    let decks: [DeckInfo]
    @Binding var selection: DeckInfo?

    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            List {
                if searchText.isEmpty {
                    row(L("Whole Collection"), level: 0, isSelected: selection == nil) { selection = nil }
                }
                ForEach(matches) { deck in
                    row(
                        searchText.isEmpty ? deck.shortName : deck.name.replacingOccurrences(of: "::", with: " › "),
                        level: searchText.isEmpty ? deck.level : 0,
                        isSelected: selection?.id == deck.id
                    ) { selection = deck }
                }
            }
            .listStyle(.plain)
            .overlay {
                if matches.isEmpty, !searchText.isEmpty { ContentUnavailableView.search(text: searchText) }
            }
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle(L("Deck"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
            }
        }
        .frame(minWidth: 360, minHeight: 480)
    }

    private var matches: [DeckInfo] {
        searchText.isEmpty ? decks : decks.filter { $0.name.localizedStandardContains(searchText) }
    }

    private func row(
        _ title: String, level: Int, isSelected: Bool, select: @escaping () -> Void
    ) -> some View {
        Button {
            select()
            dismiss()
        } label: {
            HStack {
                Text(title).foregroundStyle(palette.textPrimary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark").foregroundStyle(palette.accent).accessibilityHidden(true)
                }
            }
            .padding(.leading, CGFloat(level) * AmgiSpacing.lg)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension DeckInfo {
    /// The deck's own name, without its parents.
    var shortName: String { name.components(separatedBy: "::").last ?? name }
    var level: Int { name.components(separatedBy: "::").count - 1 }
}
