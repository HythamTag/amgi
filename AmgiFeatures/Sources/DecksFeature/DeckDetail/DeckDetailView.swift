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
    let title: String?
    let timing: TimingNote?

    @Environment(\.palette) private var palette
    @Environment(\.libraryActions) private var actions
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Dependency(\.collectionStore) private var store
    @State private var model: DeckDetailModel
    /// For starting from zero, which can be undone.
    @State private var progress: DeckProgressModel
    @State private var destination: DeckDetailDestination?
    @State private var newSubdeckName = ""
    @State private var openedCard: NoteID?
    @State private var showsAll = false
    /// The pile and the words fit beside each other.
    @State private var isWide = false
    @State private var checksCards = false
    /// A round that was just made, to open once its sheet is gone.
    @State private var newSession: DeckID?

    init(deck: DeckInfo, title: String? = nil, timing: TimingNote? = nil) {
        self.deck = deck
        self.title = title
        self.timing = timing
        _model = State(initialValue: DeckDetailModel(deck: deck))
        _progress = State(initialValue: DeckProgressModel(deck: deck))
    }

    private var currentAlert: DeckDetailAlert? {
        if case .alert(let a) = destination { return a }
        return nil
    }

    private var alertTitle: String {
        guard let alert = currentAlert else { return "" }
        switch alert {
        case .empty: return L("Empty \"\(deck.title)\"?")
        case .error(let title, _): return title
        }
    }

    var body: some View {
        contentWithToolbar
            .modifier(SheetModifier(
                destination: $destination,
                onSheetDismiss: {
                    guard let session = newSession else { return }
                    newSession = nil
                    actions.study(session)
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
                FeedbackToast(
                    feedback: progress.done ?? model.feedback,
                    onUndo: progress.done == nil ? nil : { Task { await progress.undo() } }
                ) {
                    progress.hideDone()
                    model.feedback = nil
                }
            }
            .animation(AmgiMotion.momentum, value: progress.done ?? model.feedback)
            .task(id: store.generation) {
                await model.loadCounts()
                await model.loadChildren()
                model.loadStats()
            }
    }

    private var contentWithToolbar: some View {
        ScrollView {
            if model.hasLoaded {
                LazyVStack(alignment: .leading, spacing: AmgiSpacing.xxl) {
                    head
                    if deck.isFiltered { borrowed }
                    if !model.childDecks.isEmpty { inside }
                    if !model.isEmpty { DeckCards(deck: deck, opened: $openedCard) { showsAll = true } }
                }
                .padding(.horizontal, isWide ? AmgiSpacing.xxl : AmgiSpacing.cardInset)
                .padding(.vertical, AmgiSpacing.lg)
                .frame(maxWidth: 1160)
                .frame(maxWidth: .infinity)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 760 } action: { isWide = $0 }
        .background(palette.background)
        .overlay { if !model.hasLoaded { ProgressView() } }
        .navigationDestination(item: $openedCard) { CardPage(id: $0, deck: deck).sideMenuButton() }
        .navigationDestination(isPresented: $showsAll) { AllCardsOfDeck(deck: deck, onStudy: actions.study).sideMenuButton() }
        .fullScreenCover(isPresented: $checksCards) { CardCheckView(deck: deck) }
        // The name stands beside the pile. This one is for the button that
        // goes back. In a folder the switch between its parts is in the place
        // of the title, and would go with it.
        .navigationTitle(title ?? deck.title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: title == nil || sizeClass == .compact ? .title : nil)
        .toolbar { toolbarContent }
    }

    // MARK: - Head

    private var head: some View {
        let layout = isWide
            ? AnyLayout(HStackLayout(alignment: .top, spacing: AmgiSpacing.xxl + AmgiSpacing.lg))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: AmgiSpacing.xl))
        return layout {
            DeckPile(deck: deck, tint: actions.cover(of: deck), size: isWide ? .page : .shelf)
            VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
                today
                begin
                if !deck.isFiltered, !model.isEmpty { parts }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The name, and what there is today in one or two sentences.
    private var today: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
            Text(title ?? deck.title)
                .amgiFont(.serifHero)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(model.isEmpty ? L("No cards yet") : model.counts.total > 0 ? cardsToday : L("Done for today"))
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
                .accessibilityIdentifier("deck.today")
        }
    }

    private var cardsToday: String {
        let kinds = [
            model.counts.newCount > 0 ? L("\(model.counts.newCount) new") : nil,
            model.counts.learnCount > 0 ? L("\(model.counts.learnCount) still learning") : nil,
            model.counts.reviewCount > 0 ? L("\(model.counts.reviewCount) to repeat") : nil,
        ].compactMap(\.self).joined(separator: ", ")
        let cards = L("\(model.counts.total) cards today") + ": " + kinds + "."
        return model.minutes.map { cards + "\n" + L("About \($0) minutes") + "." } ?? cards
    }

    @ViewBuilder
    private var begin: some View {
        if model.isEmpty {
            if !deck.isFiltered { StudyButton(title: L("New Card…")) { destination = .sheet(.addNote) } }
        } else {
            HStack(spacing: AmgiSpacing.lg) {
                if model.counts.total > 0 {
                    StudyButton(title: L("Start")) { actions.study(deck.id) }.accessibilityIdentifier("deck.study")
                }
                if !deck.isFiltered {
                    Button(L("Choose What to Study…")) { destination = .sheet(.choice) }
                        .frame(minHeight: 48)
                        .accessibilityIdentifier("deck.choose")
                }
            }
        }
        if model.buriedCount > 0 {
            Button(L("Bring Back \(model.buriedCount) Cards for Today"), systemImage: "arrow.uturn.up") { Task { await runUnbury() } }
                .frame(minHeight: 44)
                .disabled(model.actionInFlight)
        }
    }

    // MARK: - Parts

    /// Not for a filtered deck: it only borrows cards, and their times belong
    /// to the decks they come from.
    private var parts: some View {
        let isOpen = TimingModel.hasDraft(of: deck.id)
        return VStack(spacing: 0) {
            partRow(
                .timing, isOpen ? L("Changed, but not saved yet") : timing?.text ?? L("When your cards come back"),
                isLate: isOpen || timing?.isLate == true
            )
            partRow(.progress, L("How well you know them"))
            Divider()
        }
    }

    private func partRow(_ part: DeckPart, _ detail: String, isLate: Bool = false) -> some View {
        NavigationLink(value: DeckPartPage(deck: deck, title: title, part: part)) {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: AmgiSpacing.sm) {
                    Text(part.title).foregroundStyle(palette.textPrimary)
                    Spacer(minLength: AmgiSpacing.md)
                    if isLate {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(palette.warning).accessibilityHidden(true)
                    }
                    Text(detail)
                        .foregroundStyle(isLate ? palette.warning : palette.textSecondary)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                    Image(systemName: "chevron.forward")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textTertiary)
                        .accessibilityHidden(true)
                }
                .amgiFont(.body)
                .padding(.vertical, AmgiSpacing.sm)
                .frame(minHeight: 50)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("deck.\(part)")
    }

    private var borrowed: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            Text("This deck borrows cards from other decks. Emptying it gives them back.", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            HStack(spacing: AmgiSpacing.md) {
                Button(L("Rebuild"), systemImage: "arrow.clockwise") { Task { await runRebuild() } }
                Button(L("Empty Deck"), systemImage: "tray") { destination = .alert(.empty) }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(model.actionInFlight)
        }
    }

    private var inside: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
            ShelfTitle(title: L("Inside"))
            DeckShelf(size: .phone) {
                ForEach(model.childDecks) { child in
                    DeckTile(deck: child, tint: actions.cover(of: child.asDeckInfo), size: .phone, place: child.asDeckInfo) {
                        Button(L("Study"), systemImage: "play") { actions.study(child.id) }
                            .disabled(child.counts.total == 0)
                        Button(L("Show Cards"), systemImage: "list.bullet.rectangle") { actions.showCards(child.asDeckInfo) }
                    }
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if !deck.isFiltered {
            ToolbarItem(placement: .topBarTrailing) {
                Button { destination = .sheet(.addNote) } label: { BarLabel(L("New Card…"), systemImage: "square.and.pencil") }
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !deck.isFiltered {
                    Section {
                        Button(L("New Deck in Here…"), systemImage: "folder.badge.plus") {
                            newSubdeckName = ""
                            destination = .sheet(.createSubdeck)
                        }
                    }
                }
                if !model.isEmpty {
                    Section {
                        Button(L("Check Cards One by One…"), systemImage: "checklist") { checksCards = true }
                            .accessibilityIdentifier("deck.check")
                        if !deck.isFiltered {
                            Button(L("Start From Zero…"), systemImage: "arrow.counterclockwise") { destination = .sheet(.reset) }
                                .accessibilityIdentifier("deck.reset")
                        }
                    }
                }
                Section {
                    Button(L("Share as a File…"), systemImage: "square.and.arrow.up") {
                        Task { await runExport() }
                    }
                    .disabled(model.exportInProgress)
                }
            } label: {
                Label(L("More"), systemImage: "ellipsis")
            }
        }
    }
}

private extension DeckDetailView {
    @ViewBuilder
    func sheetContent(for sheet: DeckDetailSheet) -> some View {
        switch sheet {
        case .addNote:
            AddNoteView(preselectedDeckId: deck.id) {}
        case .exportFile(let url):
            ShareSheet(items: [url]) {
                destination = nil
                try? FileManager.default.removeItem(at: url)
            }
        case .createSubdeck:
            TextPromptSheet(
                title: L("New Deck"),
                placeholder: L("Name"),
                footer: L("It is made inside “\(deck.title)”."),
                confirmLabel: L("Create"),
                capitalization: .words,
                isValid: { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
                onConfirm: { name in await model.createSubdeck(rawName: name) },
                text: $newSubdeckName
            )
        case .choice:
            StudyChoiceSheet(deck: deck) { round in
                store.apply(CollectionChanges(card: true, deck: true, studyQueues: true))
                newSession = round
                destination = nil
            }
        case .reset:
            ResetSheet(model: progress)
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
            destination = .alert(.error(title: L("Couldn't rebuild \"\(deck.title)\""), message: err))
        }
    }

    func runEmpty() async {
        if let err = await model.empty() {
            destination = .alert(.error(title: L("Couldn't empty \"\(deck.title)\""), message: err))
        }
    }

    func runExport() async {
        switch await model.exportDeck() {
        case .success(let url):
            destination = .sheet(.exportFile(url))
        case .failure(let msg):
            destination = .alert(.error(title: L("“\(deck.title)” was not shared"), message: msg))
        }
    }

    func runUnbury() async {
        if let err = await model.unbury() {
            destination = .alert(.error(title: L("Couldn't bring the cards back"), message: err))
        }
    }
}

/// The list of all cards, with only those of one deck.
private struct AllCardsOfDeck: View {
    @State var deck: DeckInfo?
    let onStudy: (DeckID) -> Void

    var body: some View { BrowseView(deckRequest: $deck, onStudy: onStudy) }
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
