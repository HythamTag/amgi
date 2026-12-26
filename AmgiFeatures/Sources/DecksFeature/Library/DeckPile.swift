//
//  DeckPile.swift
//  DecksFeature
//

import AnkiClients
import AnkiKit
import AppShared
import BrowseFeature
import CoreGraphics
import Dependencies
import Foundation
import SwiftUI
import Theme
import UI

/// A deck as it lies on a desk: a pile of cards, with a real question on top.
struct DeckPile: View {
    struct Size {
        let width: CGFloat
        let height: CGFloat
        let letters: AmgiFont

        static let phone = Size(width: 152, height: 104, letters: .caption)
        static let shelf = Size(width: 214, height: 140, letters: .cardFront)
        static let page = Size(width: 400, height: 252, letters: .serifTitle)
    }

    let deck: DeckInfo
    let tint: FolderTint
    let size: Size

    @Environment(\.colorScheme) private var scheme
    @Dependency(\.collectionStore) private var store
    @Dependency(\.noteClient) private var notes
    @State private var question: String?

    private let shape = RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous)

    var body: some View {
        ZStack {
            shape.fill(tint.cover)
                .rotationEffect(.degrees(4))
                .offset(x: size.width * 0.03, y: size.height * 0.035)
            shape.fill(BookLook.sheetBelow)
                .rotationEffect(.degrees(-2.5))
                .offset(x: -size.width * 0.012, y: size.height * 0.03)
            top
        }
        .frame(width: size.width, height: size.height)
        // The corners of the lower cards look out.
        .padding(.trailing, size.width * 0.05)
        .padding(.vertical, size.height * 0.06)
        .task(id: store.generation) { await look() }
    }

    private var top: some View {
        ZStack(alignment: .top) {
            shape.fill(BookLook.paper(in: scheme)).amgiChromeShadow(shape, radius: 9, y: 5, opacity: 0.2)
            tint.cover.frame(height: 5)
            Text(question ?? "")
                .amgiFont(size.letters)
                .foregroundStyle(BookLook.ink)
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, size.width * 0.08)
                .padding(.vertical, AmgiSpacing.md)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(shape)
    }

    /// The next card is on top. When there is none today, any other.
    private func look() async {
        let term = DeckSearch.term(deck.name)
        for query in ["\(term) (is:due or is:new) -is:suspended", term] {
            guard let some = try? await notes.searchAll(query, PileFront.tries), !Task.isCancelled else { return }
            if let front = PileFront.pick(from: some.compactMap(NoteSummary.words)) { return question = front }
        }
        question = nil
    }
}

enum PileFront {
    /// As many cards are looked at for a good one.
    static let tries = 12

    /// The first that is easy to read from far: words only, and not many.
    static func pick(from questions: [String]) -> String? {
        let words = questions.filter { !$0.contains("\\") && !$0.contains("[$") }
        return words.first { $0.count <= 80 } ?? words.first
    }
}

/// A deck on the shelf. What else can be done with it is behind the three
/// dots, and behind a long press.
struct DeckTile<Place: Hashable, Items: View>: View {
    let deck: DeckTreeNode
    let tint: FolderTint
    let size: DeckPile.Size
    /// What a tap opens.
    let place: Place
    @ViewBuilder let items: Items

    @Environment(\.palette) private var palette

    var body: some View {
        NavigationLink(value: place) {
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                DeckPile(deck: deck.asDeckInfo, tint: tint, size: size)
                words.padding(.trailing, AmgiSpacing.xxl)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.pressScale)
        .accessibilityIdentifier("deck.\(deck.name)")
        .contextMenu { items }
        .overlay(alignment: .bottomTrailing) {
            Menu { items } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .accessibilityLabel(L("More for “\(deck.title)”"))
            }
            .accessibilityIdentifier("deck.more.\(deck.name)")
        }
        .frame(width: size.width * 1.05, alignment: .topLeading)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
            Text(deck.title)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            HStack(spacing: AmgiSpacing.xs) {
                if deck.isFiltered {
                    Image(systemName: "line.3.horizontal.decrease.circle").accessibilityLabel(L("A deck for one round"))
                }
                Text(deck.counts.total > 0 ? L("\(deck.counts.total) today") : L("Nothing today"))
            }
            .amgiFont(.caption)
            .foregroundStyle(palette.textSecondary)
        }
        .multilineTextAlignment(.leading)
    }
}

/// Piles side by side, as many as there is room for.
struct DeckShelf<Content: View>: View {
    let size: DeckPile.Size
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: size.width * 1.05, maximum: size.width * 1.05), spacing: AmgiSpacing.xl, alignment: .topLeading)],
            alignment: .leading, spacing: AmgiSpacing.xl
        ) { content }
    }
}
