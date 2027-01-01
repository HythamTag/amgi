//
//  CardMakerSheet.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import Handwriting
import PencilKit
import SwiftUI
import Theme
import UI

/// The question on top, the answer below it, and the deck.
struct CardMakerSheet: View {
    @Bindable var model: CardMakerModel
    let tools: WritingTools
    let onAdded: (DeckInfo) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var picksDeck = false
    @State private var confirmsDiscard = false

    var body: some View {
        NavigationStack {
            page
                .background(palette.background)
                .penBar(tools, isShown: isWritten)
                .navigationTitle(L("New Card"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        // The question and the answer both have room.
        .presentationSizing(.page)
        // A stroke of the pen near the edge must not throw the answer away.
        .interactiveDismissDisabled(isWritten || model.isChanged || model.isSaving)
        .sensoryFeedback(.success, trigger: model.added)
        .task { await model.load() }
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Add Card To")) { model.deck = $0 }
        }
        .subjectError($model.error)
    }

    private var isWritten: Bool { model.answerKind == .written || (!model.hasPicture && model.questionKind == .written) }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(model.added > 0 && !model.hasAnswer ? L("Done") : L("Cancel")) {
                if model.isChanged { confirmsDiscard = true } else { dismiss() }
            }
            .confirmationDialog(L("Discard this card?"), isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button(L("Discard"), role: .destructive) { dismiss() }
                Button(L("Keep Editing"), role: .cancel) {}
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(L("Add and Next")) { Task { await addAndGoOn() } }
                .disabled(!model.canSave)
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .accessibilityIdentifier("subjects.card.next")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(L("Add")) { Task { await add() } }
                .disabled(!model.canSave)
                .accessibilityIdentifier("subjects.card.add")
        }
    }

    // MARK: Page

    /// Paper stands still. Only a typed card, which can be long, is a page to
    /// scroll.
    @ViewBuilder
    private var page: some View {
        if isWritten {
            sides.frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView { sides }.scrollDismissesKeyboard(.interactively)
        }
    }

    private var sides: some View {
        VStack(spacing: AmgiSpacing.md) {
            HStack(spacing: AmgiSpacing.md) {
                PenOrKeyboard(kind: Binding(get: { model.answerKind }, set: { model.choose($0) }))
                    .accessibilityIdentifier("subjects.card.kind")
                if model.canCircle { circle }
                Spacer(minLength: 0)
                if model.added > 0 {
                    Label(L("\(model.added) cards added"), systemImage: "checkmark.circle.fill")
                        .amgiFont(.caption)
                        .foregroundStyle(palette.positive)
                        .accessibilityIdentifier("subjects.card.added")
                }
            }
            question
            answer
            place
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.md)
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
    }

    /// The answer is often on a page already: in the solution, or some slides
    /// further.
    private var circle: some View {
        Button(L("Circle the Answer"), systemImage: "lasso") {
            dismiss()
            model.onCircle?(model)
        }
        .buttonStyle(.bordered)
        .accessibilityHint(L("Goes back to the pages, and then comes back here"))
        .accessibilityIdentifier("subjects.card.circle")
    }

    @ViewBuilder
    private var question: some View {
        if !model.hasPicture, model.questionKind == .written {
            PenPaper(title: L("Question"), hint: L("Write the question"), pen: model.questionPen, tools: tools)
                .frame(minHeight: 150, maxHeight: 260)
        } else {
            PaperBox(title: L("Question")) {
                if model.hasPicture { piece }
                TypedSide(
                    hint: model.hasPicture ? L("Add words to the question") : L("What should be asked?"), text: $model.questionText,
                    lines: isWritten ? 1...3 : 1...12, id: "subjects.card.question"
                )
            } beside: {}
        }
    }

    private var piece: some View {
        Group {
            if let picture = model.picture {
                Image(uiImage: picture)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel(L("The piece you looped"))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 200)
    }

    @ViewBuilder
    private var answer: some View {
        switch model.answerKind {
        case .written:
            PenPaper(title: L("Answer"), hint: L("Write the answer"), pen: model.answerPen, tools: tools, rows: 2)
                .frame(minHeight: 200, maxHeight: .infinity)
        case .typed:
            PaperBox(title: L("Answer")) {
                TypedSide(
                    hint: L("Type the answer"), text: $model.answerText, lines: 5...40, id: "subjects.card.answer", html: model.answerHTML
                )
                if let picture = model.answerPicture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .accessibilityLabel(L("Picture"))
                    Button(L("Without the Picture"), systemImage: "minus.circle") { model.answerPicture = nil }
                        .frame(minHeight: 44)
                }
            } beside: {}
        }
    }

    /// Where the card goes, always in sight.
    private var place: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AmgiSpacing.lg) {
                deck
                Spacer(minLength: 0)
                link.fixedSize()
            }
            VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                deck
                link
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var deck: some View {
        Button { picksDeck = true } label: {
            HStack(spacing: AmgiSpacing.sm) {
                Image(systemName: "rectangle.stack")
                Text(model.deck?.name.replacingOccurrences(of: "::", with: " › ") ?? L("Choose a Deck"))
                    .lineLimit(1)
                    .truncationMode(.head)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(L("Deck"))
        .accessibilityValue(model.deck?.name ?? "")
        .accessibilityIdentifier("subjects.card.deck")
    }

    @ViewBuilder
    private var link: some View {
        if let link = model.link {
            Toggle(isOn: $model.isLinked) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(link.title)
                    Text("The slide can lie beside it when you study.", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .accessibilityIdentifier("subjects.card.link")
        }
    }

    // MARK: Done

    /// The sheet stays open for the next card.
    private func addAndGoOn() async {
        guard await model.save() else { return }
        model.startNext()
    }

    private func add() async {
        guard await model.save(), let deck = model.deck else { return }
        onAdded(deck)
        dismiss()
    }
}
