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
            Form {
                if model.added > 0 {
                    Label(L("\(model.added) cards added"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(palette.positive)
                        .accessibilityIdentifier("subjects.card.added")
                        .groupedRows()
                }
                if !model.hasPicture { Section { kinds }.groupedRows() }
                questionSection
                answerSection
                deckSection
            }
            .groupedPage()
            .navigationTitle(L("New Card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.added > 0 && !model.hasAnswer ? L("Done") : L("Cancel")) {
                        if model.hasAnswer { confirmsDiscard = true } else { dismiss() }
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
        }
        .penBar(tools, isShown: model.answerKind == .written || (!model.hasPicture && model.questionKind == .written))
        // The question and the answer both have room.
        .presentationSizing(.page)
        // A stroke of the pen near the edge must not throw the answer away.
        .interactiveDismissDisabled(model.hasAnswer || model.isSaving)
        .sensoryFeedback(.success, trigger: model.added)
        .task { await model.load() }
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Add Card To")) { model.deck = $0 }
        }
        .subjectError($model.error)
    }

    private var questionSection: some View {
        Section {
            if model.hasPicture {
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
                .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 240)
            }
            if model.hasPicture || model.questionKind == .typed {
                TextField(model.hasPicture ? L("Add words to the question") : L("What should be asked?"), text: $model.questionText, axis: .vertical)
                    .accessibilityIdentifier("subjects.card.question")
            } else {
                PenTextField(pen: model.questionPen, tools: tools, height: 150)
            }
        } header: {
            Text("Question", bundle: .module)
        }
        .groupedRows()
    }

    /// One choice for the whole card.
    private var kinds: some View {
        Picker(L("Pen or Keyboard"), selection: Binding(get: { model.answerKind }, set: { model.choose($0) })) {
            Text("Write", bundle: .module).tag(CardMakerModel.AnswerKind.written)
            Text("Type", bundle: .module).tag(CardMakerModel.AnswerKind.typed)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("subjects.card.kind")
    }

    private var answerSection: some View {
        Section {
            if model.hasPicture { kinds }
            switch model.answerKind {
            case .written:
                PenTextField(pen: model.answerPen, tools: tools, height: 320)
            case .typed:
                TextField(L("Type the answer"), text: $model.answerText, axis: .vertical)
                    .lineLimit(5...)
                    .accessibilityIdentifier("subjects.card.answer")
                if let picture = model.answerPicture {
                    Image(uiImage: picture)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .accessibilityLabel(L("Picture"))
                    Button(L("Without the Picture"), systemImage: "minus.circle") { model.answerPicture = nil }
                }
            }
        } header: {
            Text("Answer", bundle: .module)
        }
        .groupedRows()
    }

    private var deckSection: some View {
        Section {
            Button { picksDeck = true } label: {
                LabeledContent(L("Deck")) {
                    Text(model.deck?.name.replacingOccurrences(of: "::", with: " › ") ?? L("Choose…"))
                }
                .foregroundStyle(palette.textPrimary)
            }
            .accessibilityIdentifier("subjects.card.deck")
            if let link = model.link {
                Toggle(link.title, isOn: $model.isLinked)
                    .accessibilityIdentifier("subjects.card.link")
            }
        } footer: {
            if model.link != nil { Text("While you study this card, the slide can lie beside it.", bundle: .module) }
        }
        .groupedRows()
    }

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
