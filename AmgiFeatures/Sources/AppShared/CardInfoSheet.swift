//
//  CardInfoSheet.swift
//  AppShared
//

import AnkiClients
public import AnkiKit
import Dependencies
import Foundation
public import SwiftUI
import Theme
import UI

/// Where a card is, how it is scheduled, and every answer it was given.
public struct CardInfoSheet: View {
    public enum Subject: Hashable, Sendable {
        case card(CardID)
        /// All cards of a note, one at a time.
        case note(NoteID)
    }

    private struct LoadedCard: Identifiable {
        let id: CardID
        let info: CardInfo
    }

    private let subject: Subject

    @Dependency(\.cardClient) private var cardClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var cards: [LoadedCard] = []
    @State private var selection: CardID?
    @State private var firstDays: [CardID: Int] = [:]
    @State private var errorMessage: String?

    public init(_ subject: Subject) {
        self.subject = subject
    }

    public var body: some View {
        NavigationStack {
            List {
                if cards.count > 1 {
                    Picker(L("Card"), selection: $selection) {
                        ForEach(cards) { Text($0.info.template).tag(CardID?.some($0.id)) }
                    }
                    .groupedRows()
                }
                if let info = cards.first(where: { $0.id == selection })?.info {
                    Group {
                        WhyNowSection(info: info, firstDay: firstDays[selection ?? CardID(0)])
                        scheduleSection(info)
                        placeSection(info)
                        reviewSection(info)
                        if !info.history.isEmpty { historySection(info) }
                    }
                    .groupedRows()
                }
            }
            .groupedPage()
            .overlay { placeholder }
            .navigationTitle(L("Card Info"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { dismiss() }
                }
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var placeholder: some View {
        if let errorMessage {
            ContentUnavailableView(
                L("That didn't work"),
                systemImage: "exclamationmark.triangle",
                description: Text(errorMessage)
            )
        } else if cards.isEmpty {
            ProgressView()
        }
    }

    // MARK: - Sections

    private func scheduleSection(_ info: CardInfo) -> some View {
        Section(L("When It Comes")) {
            if let due = info.due { row(L("Comes Back"), dayText(due)) }
            if let position = info.newPosition { row(L("Place Among the New Cards"), "\(position)") }
            if info.intervalDays > 0 { row(L("Stays Away for"), spanText(TimeInterval(info.intervalDays) * 86_400)) }
            if let chance = info.retrievability {
                row(L("Chance You Still Know It"), chance.formatted(.percent.precision(.fractionLength(0))))
            }
            if let memory = info.memory {
                row(L("You Keep It in Mind for About"), spanText(memory.stabilityDays * 86_400))
                row(L("How Hard It Is for You"), L("\(memory.difficulty.formatted(.number.precision(.fractionLength(1)))) of 10"))
            }
            if let ease = info.easePercent { row(L("How Easy It Is for You"), "\(ease) %") }
        }
    }

    private func placeSection(_ info: CardInfo) -> some View {
        Section(L("Card")) {
            row(L("Deck"), pathText(info.deck))
            if let home = info.homeDeck { row(L("Its Own Deck"), pathText(home)) }
            row(L("Timing"), info.preset)
            row(L("Kind of Card"), info.notetype)
            row(L("Card Template"), info.template)
            row(L("Added"), dayText(info.added))
        }
    }

    private func reviewSection(_ info: CardInfo) -> some View {
        Section(L("Your Answers")) {
            row(L("Answers"), "\(info.reviews)")
            row(L("Times Forgotten"), "\(info.lapses)")
            if let first = info.firstReview { row(L("First Answer"), dayText(first)) }
            if let latest = info.latestReview { row(L("Last Answer"), dayText(latest)) }
            if info.reviews > 0 {
                row(L("Time for One"), spanText(info.averageTime))
                row(L("Time in All"), spanText(info.totalTime))
            }
        }
    }

    private func historySection(_ info: CardInfo) -> some View {
        Section(L("All Answers")) {
            ForEach(Array(info.history.enumerated()), id: \.offset) { _, review in
                LabeledContent {
                    Text(spanText(review.interval)).monospacedDigit()
                } label: {
                    Text(review.title)
                    Text(verbatim: "\(review.date.formatted(date: .abbreviated, time: .shortened)) · \(spanText(review.taken))")
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value)
                .foregroundStyle(palette.textSecondary)
                .textSelection(.enabled)
        }
    }

    // MARK: - Text

    private func dayText(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    private func pathText(_ deck: String) -> String {
        deck.replacingOccurrences(of: "::", with: " › ")
    }

    /// The largest unit only, as on the answer buttons: "3d", "2mo".
    private func spanText(_ seconds: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = seconds < 86_400 ? [.hour, .minute, .second] : [.year, .month, .day]
        return formatter.string(from: seconds) ?? ""
    }

    // MARK: - Loading

    private func load() async {
        do {
            let ids: [CardID]
            switch subject {
            case .card(let id): ids = [id]
            case .note(let id): ids = try await cardClient.cardIDsOfNotes([id])
            }
            var loaded: [LoadedCard] = []
            for id in ids {
                loaded.append(LoadedCard(id: id, info: try await cardClient.info(id)))
            }
            cards = loaded
            selection = loaded.first?.id
            for card in loaded where card.info.newPosition != nil {
                // Without it the page only says that the card is new.
                firstDays[card.id] = (try? await FirstTime().day(of: card.info)).flatMap(\.self)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension CardInfo.Review {
    /// The answer, or what happened to the card instead of one.
    var title: String {
        switch rating {
        case .again: L("Again")
        case .hard: L("Hard")
        case .good: L("Good")
        case .easy: L("Easy")
        case nil: kind == .rescheduled ? L("Date Changed") : L("Changed by Hand")
        }
    }
}
