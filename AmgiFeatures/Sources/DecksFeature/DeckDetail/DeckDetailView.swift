//
//  DeckDetailView.swift
//  DecksFeature
//
//  Created by Vladimir Gusev on 14.05.2026.
//

import SwiftUI
import AppShared
import Theme
import UI
import AnkiKit
import AnkiClients
import Dependencies
import BrowseFeature
import Foundation

struct DeckDetailView: View {
    let deck: DeckInfo

    @Environment(\.palette) private var palette
    @Environment(\.libraryActions) private var actions
    @Dependency(\.collectionStore) private var store
    @State private var model: DeckDetailModel
    @State private var destination: DeckDetailDestination?
    @State private var newSubdeckName = ""
    @State private var limitDelta = ""

    init(deck: DeckInfo) {
        self.deck = deck
        _model = State(initialValue: DeckDetailModel(deck: deck))
    }

    private var shortTitle: String {
        Self.leafName(from: deck.name)
    }

    static func leafName(from fullName: String) -> String {
        String(fullName.split(separator: "::", omittingEmptySubsequences: true).last ?? Substring(fullName))
    }

    private var currentAlert: DeckDetailAlert? {
        if case .alert(let a) = destination { return a }
        return nil
    }

    private var alertTitle: String {
        guard let alert = currentAlert else { return "" }
        switch alert {
        case .empty: return L("Empty \"\(shortTitle)\"?")
        case .error(let title, _): return title
        }
    }

    var body: some View {
        contentWithToolbar
            .modifier(SheetCoverModifier(
                destination: $destination,
                deckId: deck.id,
                onReviewDismiss: {
                    destination = nil
                    store.invalidateAll()
                },
                sheetContent: { sheet in AnyView(sheetContent(for: sheet)) }
            ))
            .modifier(AlertModifier(
                destination: $destination,
                currentAlert: currentAlert,
                alertTitle: alertTitle,
                alertActions: { AnyView(alertActions(for: $0)) },
                alertMessage: { AnyView(alertMessage(for: $0)) }
            ))
            .overlay(alignment: .bottom) {
                FeedbackToast(feedback: model.feedback) { model.feedback = nil }
            }
            .animation(AmgiMotion.momentum, value: model.feedback)
            .task(id: store.generation) {
                await model.loadCounts()
                await model.loadChildren()
                model.loadStats()
            }
    }

    private var contentWithToolbar: some View {
        List {
            if model.hasLoaded {
                Group {
                    studySection
                    if deck.isFiltered { filteredSection }
                    if !model.childDecks.isEmpty { subdeckSection }
                    if !model.isEmpty { cardsSection }
                }
                .groupedRows()
            }
        }
        .groupedPage()
        .overlay { if !model.hasLoaded { ProgressView() } }
        .navigationTitle(shortTitle)
        .toolbar { toolbarContent }
    }

    // MARK: - Sections

    @ViewBuilder
    private var studySection: some View {
        Section {
            if model.isEmpty {
                Text("No cards yet. Add some to start studying.", bundle: .module)
                    .foregroundStyle(palette.textSecondary)
                if !deck.isFiltered {
                    StudyButton(title: L("Add Note…"), systemImage: "plus") { destination = .sheet(.addNote) }
                }
            } else {
                DueSummary(
                    newCount: model.counts.newCount,
                    learnCount: model.counts.learnCount,
                    reviewCount: model.counts.reviewCount
                )
                .padding(.vertical, AmgiSpacing.sm)
                if model.counts.total > 0 {
                    StudyButton(title: L("Study")) { destination = .review }
                        .accessibilityIdentifier("deck.study")
                } else {
                    Label(L("All done for today"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(palette.positive)
                    if !deck.isFiltered { studyMoreButtons }
                }
            }
        } footer: {
            if let subtitle = model.statsSnapshot?.subtitle, !model.isEmpty { Text(subtitle) }
        }
    }

    /// With nothing left for today, the way to go on belongs on the page.
    @ViewBuilder
    private var studyMoreButtons: some View {
        Button(L("Learn More New Cards…"), systemImage: "plus.circle") { extendLimit(.new) }
        Button(L("Review More Cards…"), systemImage: "plus.circle") { extendLimit(.review) }
    }

    private var filteredSection: some View {
        Section {
            Button(L("Rebuild"), systemImage: "arrow.clockwise") { Task { await runRebuild() } }
            Button(L("Empty Deck"), systemImage: "tray") { destination = .alert(.empty) }
        } footer: {
            Text("A filtered deck borrows cards from other decks. Emptying it returns them.", bundle: .module)
        }
        .disabled(model.actionInFlight)
    }

    private var subdeckSection: some View {
        Section(L("Subdecks")) {
            ForEach(model.childDecks) { child in
                NavigationLink(value: child.asDeckInfo) {
                    HStack {
                        Text(child.name)
                        Spacer()
                        DeckCountBadges(
                            newCount: child.counts.newCount,
                            learnCount: child.counts.learnCount,
                            reviewCount: child.counts.reviewCount
                        )
                    }
                }
            }
        }
    }

    private var cardsSection: some View {
        Section(L("Cards")) {
            Button { actions.showCards(deck) } label: {
                LabeledContent {
                    HStack(spacing: AmgiSpacing.sm) {
                        if let total = model.cardTotal { Text(total, format: .number) }
                        Image(systemName: "arrow.up.forward.app").accessibilityHidden(true)
                    }
                } label: {
                    Text("Show Cards", bundle: .module)
                }
            }
            if let insights = model.statsSnapshot?.insights {
                LabeledContent(L("Mature Cards")) { Text(insights.matureCards, format: .number) }
                LabeledContent(L("Correct Answers, Last 30 Days")) {
                    Text(insights.retention30dPercent.map { "\($0) %" } ?? "–")
                }
                LabeledContent(L("Reviews per Day")) {
                    Text(insights.avgCardsPerDay.map { "\($0)" } ?? "–")
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if !deck.isFiltered {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Add Note"), systemImage: "square.and.pencil") { destination = .sheet(.addNote) }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !deck.isFiltered {
                    Section {
                        Button(L("Deck Options…"), systemImage: "slider.horizontal.3") {
                            destination = .sheet(.showDeckOptions)
                        }
                        Button(L("Create Subdeck…"), systemImage: "folder.badge.plus") {
                            newSubdeckName = ""
                            destination = .sheet(.createSubdeck)
                        }
                    }
                    Section {
                        Button(L("Increase New Limit…"), systemImage: "plus.circle") { extendLimit(.new) }
                        Button(L("Increase Review Limit…"), systemImage: "plus.circle") { extendLimit(.review) }
                    }
                }
                Section {
                    Button(L("Export Deck…"), systemImage: "square.and.arrow.up") {
                        Task { await runExport() }
                    }
                    .disabled(model.exportInProgress)
                }
            } label: {
                Label(L("More"), systemImage: "ellipsis")
            }
        }
    }

    private func extendLimit(_ kind: DeckLimitKind) {
        limitDelta = kind == .new ? Self.defaultNewDelta : Self.defaultReviewDelta
        destination = .sheet(.extendLimit(kind))
    }
}

private extension DeckDetailView {
    @ViewBuilder
    func sheetContent(for sheet: DeckDetailSheet) -> some View {
        switch sheet {
        case .addNote:
            AddNoteView(preselectedDeckId: deck.id) {}
        case .showDeckOptions:
            NavigationStack {
                DeckConfigView(deckId: deck.id, deckName: deck.name) {
                    destination = nil
                    store.apply(CollectionChanges(deck: true, studyQueues: true))
                }
            }
        case .exportFile(let url):
            ShareSheet(items: [url]) {
                destination = nil
                try? FileManager.default.removeItem(at: url)
            }
        case .createSubdeck:
            TextPromptSheet(
                title: L("Create Subdeck"),
                placeholder: L("Subdeck name"),
                footer: L("Created inside \(shortTitle)."),
                confirmLabel: L("Create"),
                capitalization: .words,
                isValid: { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                onConfirm: { name in await model.createSubdeck(rawName: name) },
                text: $newSubdeckName
            )
        case .extendLimit(let kind):
            TextPromptSheet(
                title: kind.promptTitle,
                placeholder: L("Extra cards"),
                footer: kind.promptFooter,
                confirmLabel: L("Increase"),
                keyboard: .numberPad,
                isValid: { Self.parseDelta($0) != nil },
                onConfirm: { text in await runExtendLimit(kind, delta: text) },
                text: $limitDelta
            )
        }
    }

    @ViewBuilder
    func alertActions(for alert: DeckDetailAlert) -> some View {
        switch alert {
        case .empty:
            Button(L("Empty"), role: .destructive) {
                Task { await runEmpty() }
            }
            Button(L("Cancel"), role: .cancel) {}
        case .error:
            Button(L("OK"), role: .cancel) {}
        }
    }

    @ViewBuilder
    func alertMessage(for alert: DeckDetailAlert) -> some View {
        switch alert {
        case .empty:
            Text("Cards will be returned to their home decks.", bundle: .module)
        case .error(_, let message):
            Text(message)
        }
    }

    // MARK: Action bridges (model results → destination state)

    func runRebuild() async {
        if let err = await model.rebuild() {
            destination = .alert(.error(title: L("Couldn't rebuild \"\(shortTitle)\""), message: err))
        }
    }

    func runEmpty() async {
        if let err = await model.empty() {
            destination = .alert(.error(title: L("Couldn't empty \"\(shortTitle)\""), message: err))
        }
    }

    func runExport() async {
        switch await model.exportDeck() {
        case .success(let url):
            destination = .sheet(.exportFile(url))
        case .failure(let msg):
            destination = .alert(.error(title: L("Couldn't export \"\(shortTitle)\""), message: msg))
        }
    }

    static let defaultNewDelta = "10"
    static let defaultReviewDelta = "50"

    static func parseDelta(_ text: String) -> Int32? {
        guard let value = Int32(text.trimmingCharacters(in: .whitespaces)), value > 0 else { return nil }
        return value
    }

    func runExtendLimit(_ kind: DeckLimitKind, delta: String) async -> String? {
        guard let amount = Self.parseDelta(delta) else { return nil }
        return await model.extendLimit(kind, by: amount)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    withDependencies {
        $0.deckClient = .previewValue
        $0.statsClient = .previewValue
    } operation: {
        NavigationStack {
            DeckDetailView(deck: .sample)
        }
    }
}
#endif
