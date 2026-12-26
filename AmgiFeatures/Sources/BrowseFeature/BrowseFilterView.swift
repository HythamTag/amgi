//
//  BrowseFilterView.swift
//  BrowseFeature
//

import AnkiKit
import SwiftUI
import Theme

/// Opens the filters. The filled symbol says that the list is filtered.
struct BrowseFilterButton: View {
    let model: BrowseModel
    @State private var isPresented = false

    var body: some View {
        Button(
            L("Filter"),
            systemImage: model.isFiltered
                ? "line.3.horizontal.decrease.circle.fill"
                : "line.3.horizontal.decrease.circle"
        ) {
            isPresented = true
        }
        .popover(isPresented: $isPresented) {
            BrowseFilterView(model: model)
                .frame(minWidth: 340, minHeight: 520)
        }
    }
}

struct BrowseFilterView: View {
    @Bindable var model: BrowseModel
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if searchText.isEmpty {
                    Section(L("Cards")) {
                        ForEach(BrowseCardState.allCases.filter { $0 != .marked || model.hasStars }, id: \.self) { state in
                            row(isOn: model.activeState == state) {
                                model.activeState = model.activeState == state ? nil : state
                            } label: {
                                Label(state.title, systemImage: state.symbol)
                            }
                        }
                    }
                }
                if !decks.isEmpty {
                    Section(L("Deck")) {
                        ForEach(decks) { deck in
                            row(isOn: model.activeDeck?.id == deck.id) {
                                model.activeDeck = model.activeDeck?.id == deck.id ? nil : deck
                            } label: {
                                DeckName(deck: deck, showsPath: !searchText.isEmpty)
                            }
                        }
                    }
                }
                if !tags.isEmpty {
                    Section(L("Tags")) {
                        ForEach(tags, id: \.self) { tag in
                            row(isOn: model.activeTag == tag) {
                                model.activeTag = model.activeTag == tag ? nil : tag
                            } label: {
                                Text(tag)
                            }
                        }
                    }
                }
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: L("Search decks and tags")
            )
            .navigationTitle(L("Filter"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Clear")) { model.clearFilters() }
                        .disabled(!model.isFiltered)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
    }

    private var decks: [DeckInfo] {
        searchText.isEmpty
            ? model.allDecks
            : model.allDecks.filter { $0.name.localizedStandardContains(searchText) }
    }

    private var tags: [String] {
        searchText.isEmpty ? model.allTags : model.allTags.filter { $0.localizedStandardContains(searchText) }
    }

    private func row(
        isOn: Bool,
        toggle: @escaping () -> Void,
        @ViewBuilder label: () -> some View
    ) -> some View {
        let content = label()
        return Button(action: toggle) {
            HStack {
                content
                Spacer()
                if isOn {
                    Image(systemName: "checkmark")
                        .amgiFont(.bodyEmphasis)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A deck's own name, indented under its parent; with the full path when the
/// parent is not on screen.
private struct DeckName: View {
    @Environment(\.palette) private var palette
    let deck: DeckInfo
    let showsPath: Bool

    var body: some View {
        let path = deck.name.components(separatedBy: "::")
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(deck.title)
            if showsPath, path.count > 1 {
                Text(path.dropLast().joined(separator: " › "))
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(.leading, showsPath ? 0 : CGFloat(path.count - 1) * AmgiSpacing.lg)
    }
}
