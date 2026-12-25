//
//  CardDetail.swift
//  BrowseFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import AppShared
import Dependencies
import SwiftUI
import Theme
import UI

/// The cards of one note, for the page beside the list.
@Observable
@MainActor
final class CardDetailModel {
    struct Card: Identifiable, Equatable {
        let id: CardID
        let ordinal: UInt32
        let info: CardInfo
        var status: CardStatus { CardStatus(info) }
    }

    private(set) var note: NoteRecord?
    private(set) var cards: [Card] = []
    private(set) var drawn: [CardID: RenderedCard] = [:]
    private(set) var isMissing = false
    var chosen: CardID?

    var card: Card? { cards.first { $0.id == chosen } ?? cards.first }

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.cardRenderingService) private var rendering

    func load(_ id: NoteID) async {
        guard let note = try? await noteClient.fetch(id) else {
            isMissing = true
            return
        }
        var cards: [Card] = []
        for record in (try? await cardClient.fetchByNote(id)) ?? [] {
            guard let info = try? await cardClient.info(record.id) else { continue }
            cards.append(Card(id: record.id, ordinal: UInt32(clamping: record.ord), info: info))
        }
        guard !Task.isCancelled else { return }
        self.note = note
        self.cards = cards.sorted { $0.ordinal < $1.ordinal }
        await draw(again: true)
    }

    /// Draws the chosen card. The others wait until they are chosen.
    func draw(again: Bool = false) async {
        guard let id = card?.id, again || drawn[id] == nil else { return }
        let service = rendering
        let fresh = try? await backendOffload { try service.renderCard(id) }
        if again { drawn = [:] }
        drawn[id] = fresh ?? RenderedCard(frontHTML: "", backHTML: "", cardCSS: "")
    }
}

/// One card as it looks in study, when it comes back, and what can be done
/// with it.
struct CardDetail: View {
    let model: BrowseModel
    let id: NoteID
    let present: (BrowseDestination) -> Void

    @Environment(\.palette) private var palette
    @State private var detail = CardDetailModel()

    var body: some View {
        Group {
            if let card = detail.card {
                VStack(spacing: 0) {
                    if detail.cards.count > 1 { cardPicker }
                    CardFace(card: detail.drawn[card.id], ordinal: card.ordinal)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    CardDateBar(card: card, isPaused: model.suspended.contains(id)) { change in
                        Task { await model.perform(.cards(change), on: [id]) }
                    } onChangeDate: {
                        present(.dueDate([id]))
                    }
                }
            } else if detail.isMissing {
                ContentUnavailableView(L("This card is gone"), systemImage: "questionmark.folder")
            } else {
                ProgressView()
            }
        }
        .background(palette.background)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Edit")) { if let note = detail.note { present(.edit(note)) } }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(detail.note == nil)
                    .accessibilityIdentifier("card.edit")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NoteActionButtons(model: model, ids: [id], present: present)
                } label: {
                    Label(L("Card Actions"), systemImage: "ellipsis")
                }
            }
        }
        .task(id: model.revision) { await detail.load(id) }
        .task(id: detail.chosen) { await detail.draw() }
    }

    private var cardPicker: some View {
        Picker(L("Card"), selection: Binding(get: { detail.card?.id }, set: { detail.chosen = $0 })) {
            ForEach(detail.cards) { card in
                Text(verbatim: "\(card.info.template)").tag(CardID?.some(card.id))
            }
        }
        .pickerStyle(.menu)
        .padding(AmgiSpacing.sm)
    }
}

/// When the card comes back, its last answers, and the ways to change that.
struct CardDateBar: View {
    let card: CardDetailModel.Card
    let isPaused: Bool
    let onChange: (CardChange) -> Void
    let onChangeDate: () -> Void

    @Environment(\.palette) private var palette

    /// The oldest first, the way one reads.
    private var answers: [Rating] { card.info.history.compactMap(\.rating).prefix(8).reversed() }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.lg) {
                facts
                Spacer(minLength: 0)
                buttons
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                facts
                buttons
            }
        }
        .padding(AmgiSpacing.lg)
        .frame(maxWidth: .infinity)
        .background(palette.surface)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            HStack(spacing: AmgiSpacing.xs) {
                CardStatusSign(status: card.status, isPaused: isPaused)
                Text(card.status.text(isPaused: isPaused))
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
            }
            if !answers.isEmpty {
                HStack(spacing: AmgiSpacing.xs) {
                    Text("Last answers", bundle: .module)
                        .foregroundStyle(palette.textSecondary)
                    ForEach(Array(answers.enumerated()), id: \.offset) { _, rating in
                        Image(systemName: rating == .again ? "xmark" : "checkmark")
                            .foregroundStyle(rating == .again ? palette.danger : palette.positive)
                    }
                }
                .amgiFont(.caption)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("\(answers.count(where: { $0 != .again })) of the last \(answers.count) answers were right"))
            }
        }
        .lineLimit(1)
    }

    private var buttons: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button(L("Change Date"), systemImage: "calendar", action: onChangeDate)
                .accessibilityIdentifier("card.date")
            Button(isPaused ? L("Bring Back") : L("Pause"), systemImage: isPaused ? "play" : "pause") {
                onChange(isPaused ? .unsuspend : .suspend)
            }
        }
        .buttonStyle(.bordered)
        .lineLimit(1)
        .fixedSize()
    }
}
