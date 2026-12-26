//
//  DeckCards.swift
//  BrowseFeature
//

package import AnkiKit
import AppShared
import CoreGraphics
package import SwiftUI
import Theme
import UI

/// The first cards of a deck, each as a small card, and the way to all of
/// them.
package struct DeckCards: View {
    private let deck: DeckInfo
    @Binding private var opened: NoteID?
    private let onAll: () -> Void
    @State private var model: BrowseModel

    /// More would hide what stands below.
    private static let shown = 12

    /// - Parameters:
    ///   - opened: the card a tap asks to see. Show it with `CardPage`.
    ///   - onAll: asks for `BrowseView` with this deck.
    package init(deck: DeckInfo, opened: Binding<NoteID?>, onAll: @escaping () -> Void) {
        self.deck = deck
        _opened = opened
        self.onAll = onAll
        _model = State(initialValue: BrowseModel(in: deck))
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            ShelfTitle(title: L("Cards")) {
                if !model.noteIDs.isEmpty {
                    Button(L("See All \(model.noteIDs.count)"), action: onAll)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("deck.allCards")
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: AmgiSpacing.lg)], spacing: AmgiSpacing.lg) {
                ForEach(model.noteIDs.prefix(Self.shown), id: \.self) { id in
                    Button { opened = id } label: { SmallCard(model: model, id: id) }
                        .buttonStyle(.pressScale)
                        .accessibilityIdentifier("deck.card")
                }
            }
        }
        .task(id: model.generation) { await model.loadContext() }
        .task(id: model.searchKey) { await model.performSearch() }
    }
}

/// A question on its card, and when it comes back.
private struct SmallCard: View {
    let model: BrowseModel
    let id: NoteID

    @Environment(\.palette) private var palette
    @State private var loaded: NoteSummary?
    @State private var status: CardStatus?

    private let shape = RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)

    var body: some View {
        let summary = loaded ?? model.cachedSummary(for: id)
        let isPaused = model.suspended.contains(id)
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text(summary?.title ?? L("Loading…"))
                .amgiFont(.cardFront)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .redacted(reason: summary == nil ? .placeholder : [])
            Spacer(minLength: 0)
            HStack(spacing: AmgiSpacing.xs) {
                CardStatusSign(status: status, isPaused: isPaused)
                Text(status?.text(isPaused: isPaused) ?? " ")
                    .amgiFont(.caption)
                    .foregroundStyle(status?.level == .missed && !isPaused ? palette.danger : palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                CardMarks(model: model, id: id, isMarked: summary?.isMarked == true)
            }
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background { shape.fill(palette.surfaceElevated).amgiChromeShadow(shape, radius: 4, y: 2, opacity: 0.08) }
        .contentShape(shape)
        .accessibilityElement(children: .combine)
        .task(id: model.revision) {
            if let fresh = await model.summary(for: id) { loaded = fresh }
            if let fresh = await model.status(of: id) { status = fresh }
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
        _model = State(initialValue: BrowseModel(in: deck))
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
