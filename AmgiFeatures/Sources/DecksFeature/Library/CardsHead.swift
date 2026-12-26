//
//  CardsHead.swift
//  DecksFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme

/// How many cards there are today, and the one button to begin.
struct CardsHead: View {
    let cards: Int
    let minutes: Int?
    /// The deck to begin with. `nil` when all are done.
    let first: DeckTreeNode?
    /// There are more decks with cards for today.
    let hasMore: Bool
    let onStudy: (DeckID) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let layout = sizeClass == .compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AmgiSpacing.lg)) : AnyLayout(HStackLayout(spacing: AmgiSpacing.xl))
        layout {
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text(first == nil ? L("Cards are done") : L("\(cards) cards today"))
                    .amgiFont(.serifHero)
                    .foregroundStyle(palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let detail {
                    Text(detail)
                        .amgiFont(.body)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("library.head")
            if let first {
                StudyButton(title: L("Start")) { onStudy(first.id) }
                    .accessibilityIdentifier("library.start")
            }
        }
    }

    private var detail: String? {
        guard let first else { return L("New cards come tomorrow.") }
        let time = minutes.map { L("About \($0) minutes") }
        guard hasMore else { return time }
        let begin = L("Begins with \(first.title)")
        return time.map { "\($0). \(begin)." } ?? begin
    }
}
