//
//  NotOnMapSheet.swift
//  SubjectsFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// Cards of the lecture that are in no box yet. Each one goes into the box of
/// its slide.
struct NotOnMapSheet: View {
    let map: MapModel
    let about: PageItem.Source
    let cards: [Int: [SlideCard]]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var count: Int { cards.values.reduce(0) { $0 + $1.count } }

    var body: some View {
        NavigationStack {
            List {
                ForEach(cards.keys.sorted(), id: \.self) { page in
                    Section {
                        ForEach(cards[page] ?? []) { row($0, page: page) }
                    } header: {
                        Text("Page \(page + 1), into “\(target(of: page))”", bundle: .module)
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .overlay {
                if cards.isEmpty { ContentUnavailableView(L("All Cards Are on the Map"), systemImage: "checkmark.circle") }
            }
            .navigationTitle(L("Not on the Map"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if count > 0 {
                    Button {
                        put(cards.mapValues { $0.map(\.id.rawValue) })
                        dismiss()
                    } label: {
                        Text(count == 1 ? L("Put It On") : L("Put All \(count) On")).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AmgiPrimaryButtonStyle())
                    .padding(AmgiSpacing.lg)
                    .background(palette.background)
                    .accessibilityIdentifier("map.missing.all")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ card: SlideCard, page: Int) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(card.shownQuestion)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                if !card.answer.isEmpty {
                    Text(card.answer)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Button(L("Put On")) { put([page: [card.id.rawValue]]) }
                .buttonStyle(.bordered)
                .accessibilityLabel(L("Put “\(card.shownQuestion)” on the map"))
        }
    }

    private func target(of page: Int) -> String {
        guard let box = map.map.home(of: page, in: about, title: newTitle) else { return newTitle(page) }
        return box.title.isEmpty ? L("No Name") : box.title
    }

    private func newTitle(_ page: Int) -> String { L("Page \(page + 1)") }

    private func put(_ cards: [Int: [Int64]]) {
        map.change { $0.put(cards, of: about, title: newTitle) }
    }
}
