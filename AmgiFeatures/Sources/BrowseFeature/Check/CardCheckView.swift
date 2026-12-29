//
//  CardCheckView.swift
//  BrowseFeature
//

import AnkiClients
package import AnkiKit
import AppShared
package import SwiftUI
import Theme

/// Reads the cards of a list one after the other, to find the wrong ones
/// before they are learned. It is no studying: nothing here is an answer.
package struct CardCheckView: View {
    private let title: String
    private let loadsDeck: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var model: BrowseModel
    @State private var round: CheckRound?
    @State private var detail = CardDetailModel()
    @State private var destination: BrowseDestination?
    @State private var deleted: (id: NoteID, place: Int)?
    @State private var note: String?

    private let store = CheckedCards.live

    /// The cards that a list shows now, in its order.
    init(_ ids: [NoteID], model: BrowseModel, title: String) {
        self.title = title
        loadsDeck = false
        _model = State(initialValue: model)
        _round = State(initialValue: CheckRound(ids, checked: CheckedCards.live.load()))
    }

    /// All cards of a deck, also of the decks inside.
    package init(deck: DeckInfo) {
        title = deck.title
        loadsDeck = true
        let model = BrowseModel()
        model.activeDeck = deck
        _model = State(initialValue: model)
    }

    package var body: some View {
        NavigationStack {
            content
                .background(palette.background)
                .navigationTitle(L("Check Cards"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .overlay(alignment: .bottom) {
                    FeedbackToast(feedback: note, onUndo: deleted == nil ? nil : { undoDelete() }, onDismiss: hideNote)
                        .padding(.bottom, 80)
                }
                .animation(AmgiMotion.momentum, value: note)
        }
        .modifier(BrowsePresentations(model: model, destination: $destination))
        .task { await start() }
        .task(id: LoadKey(id: round?.current, generation: model.generation)) {
            if let id = round?.current { await detail.load(id) }
        }
        .interactiveDismissDisabled()
    }

    private struct LoadKey: Equatable {
        let id: NoteID?
        let generation: Int
    }

    private func start() async {
        await model.loadContext()
        guard loadsDeck, round == nil else { return }
        await model.performSearch(debounce: .zero)
        round = CheckRound(model.noteIDs, checked: store.load())
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if let round {
            if round.current != nil {
                VStack(spacing: 0) {
                    ProgressView(value: Double(round.checkedCount), total: Double(max(round.ids.count, 1)))
                        .accessibilityLabel(L("Checked"))
                    card
                }
                .safeAreaInset(edge: .bottom, spacing: 0) { answers }
            } else {
                end(round)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var card: some View {
        CardFace(card: detail.card.flatMap { detail.drawn[$0.id] }, ordinal: detail.card?.ordinal ?? 0)
            .frame(maxWidth: 900, maxHeight: .infinity)
            .id(round?.current)
            .deskSheet(palette.surfaceElevated)
            .overlay(alignment: .topTrailing) {
                if let id = round?.current, round?.checked.contains(id) == true {
                    Label(L("Checked"), systemImage: "checkmark.circle.fill")
                        .amgiFont(.captionBold)
                        .foregroundStyle(palette.positive)
                        .padding(AmgiSpacing.md)
                }
            }
            .padding(AmgiSpacing.lg)
    }

    private func end(_ round: CheckRound) -> some View {
        ContentUnavailableView {
            Label(
                round.ids.isEmpty ? L("No Cards Here") : round.isFinished ? L("All Cards Are Checked") : L("That Was the Last One"),
                systemImage: round.isFinished ? "checkmark.circle" : "rectangle.stack"
            )
        } description: {
            if !round.isFinished, !round.ids.isEmpty {
                Text("\(round.ids.count - round.checkedCount) cards are still open.", bundle: .module)
            }
        } actions: {
            if round.isFinished {
                Button(L("Check Them Again")) {
                    self.round?.again()
                    save()
                }
            } else if !round.ids.isEmpty {
                Button(L("Go to the Open Ones")) { self.round?.toOpenOnes() }
            }
            Button(L("Done")) { dismiss() }
        }
        .accessibilityIdentifier("check.end")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Close"), systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).accessibilityIdentifier("check.close")
        }
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(title).amgiFont(.bodyEmphasis).lineLimit(1)
                if let round, round.current != nil {
                    Text("Card \(round.index + 1) of \(round.ids.count), \(round.checkedCount) checked", bundle: .module)
                        .amgiFont(.caption, .monospacedDigits)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("check.count")
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(L("Previous Card"), systemImage: "chevron.backward") { step { $0.back() } }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(round?.hasPrevious != true)
            Button(L("Next Card"), systemImage: "chevron.forward") { step { $0.forward() } }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(round?.hasNext != true)
                .accessibilityIdentifier("check.next")
        }
    }

    // MARK: Answers

    /// Good is the largest: most cards are.
    private var answers: some View {
        HStack(spacing: AmgiSpacing.sm) {
            Button(L("Delete"), systemImage: "trash", role: .destructive) { delete() }
                .accessibilityIdentifier("check.delete")
            Button(isFlagged ? L("Not Later") : L("Later"), systemImage: isFlagged ? "flag.slash" : "flag") { flag() }
                .accessibilityIdentifier("check.later")
            Button(L("Fix"), systemImage: "square.and.pencil") {
                hideNote()
                if let note = detail.note { destination = .edit(note) }
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(detail.note == nil)
            .accessibilityIdentifier("check.fix")
            Button { step { $0.check() } } label: {
                Label(L("Good"), systemImage: "checkmark").frame(maxWidth: sizeClass == .compact ? nil : 200)
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accentFill)
            .keyboardShortcut(.return, modifiers: [])
            .accessibilityIdentifier("check.good")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .labelStyle(CheckLabelStyle(isShort: sizeClass == .compact))
        .lineLimit(1)
        .disabled(round?.current == nil)
        .padding(AmgiSpacing.md)
        .frame(maxWidth: .infinity)
        .background(palette.background)
    }

    private var isFlagged: Bool { round?.current.map { model.flags[$0] != nil } ?? false }

    private func step(_ change: (inout CheckRound) -> Void) {
        hideNote()
        guard var new = round else { return }
        let before = new.checked
        change(&new)
        round = new
        if new.checked != before { save() }
    }

    private func save() {
        guard let round else { return }
        // Cards of other lists stay checked.
        let others = store.load().subtracting(round.ids)
        do {
            try store.save(others.union(round.checked))
        } catch {
            model.errorMessage = error.localizedDescription
        }
    }

    private func hideNote() {
        note = nil
        deleted = nil
    }

    /// The flag is the one of All Cards, so the card is found again there.
    private func flag() {
        guard let id = round?.current else { return }
        let clears = isFlagged
        hideNote()
        Task {
            await model.perform(.cards(.flag(clears ? 0 : 1)), on: [id])
            await model.loadContext()
            if !clears, round?.current == id { round?.forward() }
        }
    }

    private func delete() {
        guard let id = round?.current, let place = round?.ids.firstIndex(of: id) else { return }
        hideNote()
        Task {
            await model.perform(.delete, on: [id])
            guard model.errorMessage == nil else { return }
            round?.drop(id)
            deleted = (id, place)
            note = L("Card deleted")
        }
    }

    private func undoDelete() {
        guard let gone = deleted else { return }
        hideNote()
        Task {
            await model.undo()
            guard model.errorMessage == nil else { return }
            round?.putBack(gone.id, at: gone.place)
        }
    }
}

/// On a small screen the symbols are enough, but not for "Good".
private struct CheckLabelStyle: LabelStyle {
    let isShort: Bool

    func makeBody(configuration: Configuration) -> some View {
        if isShort {
            VStack(spacing: AmgiSpacing.xxs) {
                configuration.icon
                configuration.title.amgiFont(.micro)
            }
        } else {
            HStack(spacing: AmgiSpacing.sm) {
                configuration.icon
                configuration.title
            }
        }
    }
}
