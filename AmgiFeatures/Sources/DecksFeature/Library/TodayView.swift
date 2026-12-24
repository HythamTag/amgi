//
//  TodayView.swift
//  DecksFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// What is due today and which decks it is in, with one tap to start.
struct TodayView: View {
    let model: LibraryModel
    let onOpen: (DeckID) -> Void
    let onCreate: () -> Void
    let onImport: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.libraryActions) private var actions

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.background)
            .navigationTitle(L("Today"))
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label(L("Couldn't Load Your Decks"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) { Task { await model.load() } }
            }
        case .loaded where model.decks.isEmpty:
            ContentUnavailableView {
                Label(L("No Decks Yet"), systemImage: "rectangle.stack")
            } description: {
                Text("Import a deck file, or make your own deck and add cards to it.", bundle: .module)
            } actions: {
                Button(L("Import Deck…"), action: onImport).buttonStyle(.borderedProminent)
                Button(L("New Deck…"), action: onCreate)
            }
        case .loaded:
            page
        }
    }

    private var page: some View {
        List {
            Group {
                summary
                if model.dueDecks.count > 1 { dueDecks }
                activity
            }
            .groupedRows()
        }
        .groupedPage()
        .refreshable { await model.load() }
    }

    private var summary: some View {
        Section {
            DueSummary(
                newCount: model.due.newCount,
                learnCount: model.due.learnCount,
                reviewCount: model.due.reviewCount
            )
            .padding(.vertical, AmgiSpacing.sm)
            if let next = model.dueDecks.first {
                StudyButton(title: L("Study \(next.name)")) { actions.study(next.id) }
            } else {
                Label(L("All done for today"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(palette.positive)
            }
        }
    }

    private var dueDecks: some View {
        Section(L("Due Decks")) {
            ForEach(model.dueDecks) { deck in
                HStack(spacing: AmgiSpacing.md) {
                    Button { onOpen(deck.id) } label: {
                        VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                            Text(deck.name).foregroundStyle(palette.textPrimary)
                            DeckCountBadges(
                                newCount: deck.counts.newCount,
                                learnCount: deck.counts.learnCount,
                                reviewCount: deck.counts.reviewCount
                            )
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button(L("Study")) { actions.study(deck.id) }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .accessibilityLabel(L("Study \(deck.name)"))
                }
            }
        }
    }

    @ViewBuilder
    private var activity: some View {
        if let activity = model.activity {
            Section {
                LabeledContent(L("Study Streak")) {
                    Text("\(activity.streak) days", bundle: .module)
                }
            }
            Section {
                ActivityHeatmapCard(data: activity.heatmap)
                    .listRowInsets(EdgeInsets())
            }
        }
    }
}

/// The one prominent button of a page.
struct StudyButton: View {
    @Environment(\.palette) private var palette
    let title: String
    var systemImage = "play.fill"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.onAccent)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(palette.accent)
        .controlSize(.large)
    }
}
