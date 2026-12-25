//
//  NoteGroups.swift
//  BrowseFeature
//

import AnkiKit
import SwiftUI
import Theme

/// The notes of one deck, without those of the decks inside it.
struct NoteGroup: Identifiable, Equatable {
    let deck: DeckInfo
    let noteIDs: [NoteID]
    /// How many of them come today.
    let today: Int

    var id: DeckID { deck.id }
    private var path: [String] { deck.name.components(separatedBy: "::") }
    var title: String { path.last ?? deck.name }

    /// The decks above it, below `root`. `nil` when there are none.
    func parents(below root: DeckInfo?) -> String? {
        let hidden = root.map { $0.name.components(separatedBy: "::").count } ?? 0
        let parents = path.dropLast().dropFirst(hidden)
        return parents.isEmpty ? nil : parents.joined(separator: " › ")
    }

    /// Puts each note in the first deck that has one of its cards, in the
    /// order of `order`.
    /// - Parameter rest: the deck for notes that are in none of the others, so
    ///   that no note is missing. Without it they are left out.
    static func make(
        _ found: [(deck: DeckInfo, notes: [NoteID])], order: [NoteID], due: Set<NoteID>, rest: DeckInfo? = nil
    ) -> [NoteGroup] {
        let places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var taken: Set<NoteID> = []
        let groups = found.compactMap { deck, notes -> NoteGroup? in
            let own = notes.filter { places[$0] != nil && taken.insert($0).inserted }
                .sorted { places[$0, default: 0] < places[$1, default: 0] }
            guard !own.isEmpty else { return nil }
            return NoteGroup(deck: deck, noteIDs: own, today: own.count { due.contains($0) })
        }
        let left = order.filter { !taken.contains($0) }
        guard let rest, !left.isEmpty else { return groups }
        return groups + [NoteGroup(deck: rest, noteIDs: left, today: left.count { due.contains($0) })]
    }
}

/// Opens and closes a group.
struct NoteGroupHeader: View {
    let group: NoteGroup
    let root: DeckInfo?
    let isOpen: Bool
    let toggle: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "chevron.right")
                    .amgiFont(.captionBold)
                    .foregroundStyle(palette.textTertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.title)
                        .amgiFont(.bodyEmphasis)
                        .foregroundStyle(palette.textPrimary)
                    if let parents = group.parents(below: root) {
                        Text(parents)
                            .amgiFont(.micro)
                            .foregroundStyle(palette.textSecondary)
                            .truncationMode(.head)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: AmgiSpacing.sm)
                if group.today > 0 {
                    Text("\(group.today) today", bundle: .module)
                        .amgiFont(.micro)
                        .foregroundStyle(palette.accent)
                        .padding(.horizontal, AmgiSpacing.sm)
                        .padding(.vertical, AmgiSpacing.xxs)
                        .background(palette.accentSoft, in: .capsule)
                }
                Text(group.noteIDs.count, format: .number)
                    .amgiFont(.caption, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isOpen ? L("Open") : L("Closed"))
        .accessibilityIdentifier("browse.group")
    }
}

/// The filters that are used most, with what they would show, and every other
/// filter that is on, to take it off.
struct BrowseFilterChips: View {
    let model: BrowseModel

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: AmgiSpacing.sm) {
                Chip(title: L("All"), count: model.counts[nil], isOn: model.activeState == nil) { model.activeState = nil }
                ForEach(BrowseCardState.quick, id: \.self) { state in
                    let isOn = model.activeState == state
                    Chip(title: state.title, count: model.counts[state], isOn: isOn) {
                        model.activeState = isOn ? nil : state
                    }
                }
                if let state = model.activeState, !BrowseCardState.quick.contains(state) {
                    RemovableChip(title: state.title) { model.activeState = nil }
                }
                if let deck = model.activeDeck {
                    RemovableChip(title: deck.name.components(separatedBy: "::").last ?? deck.name) { model.activeDeck = nil }
                }
                if let tag = model.activeTag {
                    RemovableChip(title: tag) { model.activeTag = nil }
                }
            }
            .padding(.horizontal, AmgiSpacing.lg)
            .padding(.vertical, AmgiSpacing.sm)
        }
        .scrollIndicators(.hidden)
    }

    private struct Chip: View {
        let title: String
        let count: Int?
        let isOn: Bool
        let action: () -> Void

        @Environment(\.palette) private var palette

        var body: some View {
            Button(action: action) {
                HStack(spacing: AmgiSpacing.xs) {
                    Text(title).amgiFont(.captionBold)
                    if let count { Text(count, format: .number).amgiFont(.micro, .monospacedDigits) }
                }
                .foregroundStyle(isOn ? palette.onAccent : palette.textPrimary)
                .padding(.horizontal, AmgiSpacing.md)
                .frame(minHeight: 36)
                .background(isOn ? palette.accent : palette.surface, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }

    private struct RemovableChip: View {
        let title: String
        let remove: () -> Void

        @Environment(\.palette) private var palette

        var body: some View {
            Button(action: remove) {
                HStack(spacing: AmgiSpacing.xs) {
                    Text(title).amgiFont(.captionBold).lineLimit(1)
                    Image(systemName: "xmark").amgiFont(.micro)
                }
                .foregroundStyle(palette.accent)
                .padding(.horizontal, AmgiSpacing.md)
                .frame(minHeight: 36)
                .background(palette.accentSoft, in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Filter: \(title)"))
            .accessibilityHint(L("Takes this filter off"))
        }
    }
}
