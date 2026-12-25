//
//  CardTable.swift
//  BrowseFeature
//

import AnkiKit
import SwiftUI
import Theme

/// The columns of the wide card list.
enum CardColumn: Hashable, CaseIterable {
    case question, deck, comesBack, gap, missed, memory

    /// Under the name of a deck, the deck of each card says nothing new.
    static func shown(isGrouped: Bool) -> [Self] {
        allCases.filter { $0 != .deck || !isGrouped }
    }

    var title: String {
        switch self {
        case .question: L("Question")
        case .deck: L("Deck")
        case .comesBack: L("Comes Back")
        case .gap: L("Break")
        case .missed: L("Missed")
        case .memory: L("Memory")
        }
    }

    /// `nil` takes the place that is left.
    var width: Double? {
        switch self {
        case .question: nil
        case .deck: 160
        case .comesBack: 120
        case .gap: 84
        case .missed: 72
        case .memory: 80
        }
    }

    /// What a tap on the title sorts by. The engine can't sort by deck or
    /// memory.
    var order: NoteSortOrder? {
        switch self {
        case .question: .sortField
        case .comesBack: .due
        case .gap: .interval
        case .missed: .lapses
        case .deck, .memory: nil
        }
    }

    func text(_ status: CardStatus, isPaused: Bool) -> String {
        switch self {
        case .question: ""
        case .deck: status.deck
        case .comesBack: isPaused ? L("Paused") : status.due.map { CardStatus.day($0) } ?? L("New")
        case .gap: status.gap ?? ""
        case .missed: status.misses == 0 ? "" : status.misses.formatted()
        case .memory: status.memory?.formatted(.percent.precision(.fractionLength(0))) ?? ""
        }
    }
}

/// One line of the table. The titles and the cards share it, so that they
/// always stand under each other.
struct CardTableLine<Cell: View>: View {
    let columns: [CardColumn]
    @ViewBuilder let cell: (CardColumn) -> Cell

    /// The columns grow with the text.
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    var body: some View {
        HStack(spacing: AmgiSpacing.md) {
            ForEach(columns, id: \.self) { column in
                if let width = column.width {
                    cell(column).frame(width: width * scale, alignment: .leading)
                } else {
                    cell(column).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .lineLimit(1)
    }
}

/// The titles above the table. A tap sorts by the column.
struct CardTableHeader: View {
    @Bindable var model: BrowseModel

    @Environment(\.palette) private var palette

    var body: some View {
        CardTableLine(columns: CardColumn.shown(isGrouped: model.isGrouped)) { column in
            if let order = column.order {
                let isOn = model.sortOrder == order
                Button { model.sortOrder = isOn ? .created : order } label: {
                    HStack(spacing: AmgiSpacing.xxs) {
                        Text(column.title)
                        if isOn { Image(systemName: order.isDownward ? "chevron.down" : "chevron.up").accessibilityHidden(true) }
                    }
                    .foregroundStyle(isOn ? palette.accent : palette.textSecondary)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Sorts the cards"))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            } else {
                Text(column.title).foregroundStyle(palette.textSecondary)
            }
        }
        .amgiFont(.captionBold)
        .padding(.horizontal, AmgiSpacing.xl)
        .overlay(alignment: .bottom) { Divider() }
    }
}
