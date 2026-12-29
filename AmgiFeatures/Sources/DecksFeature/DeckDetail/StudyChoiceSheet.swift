//
//  StudyChoiceSheet.swift
//  DecksFeature
//

import AnkiKit
import SwiftUI
import Theme
import UI

/// What do I want to study now? From a whole chapter to only the cards I got
/// wrong.
struct StudyChoiceSheet: View {
    /// Called with the deck of the round.
    let onStart: (DeckID) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var model: StudyChoiceModel

    init(deck: DeckInfo, onStart: @escaping (DeckID) -> Void) {
        self.onStart = onStart
        _model = State(initialValue: StudyChoiceModel(deck: deck))
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    kinds
                    if model.parts.count > 1 { parts }
                    how
                }
                .groupedRows()
            }
            .groupedPage()
            .disabled(model.isWorking)
            .safeAreaInset(edge: .bottom) { start }
            .navigationTitle(L("What to Study"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
            }
            .alert(L("That didn't work"), isPresented: Binding { model.error != nil } set: { if !$0 { model.error = nil } }) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text(model.error ?? "")
            }
        }
        .task { await model.loadParts() }
        .task(id: model.chosen) { await model.countAll() }
    }

    private var kinds: some View {
        Section {
            ForEach(StudyChoiceModel.Kind.allCases, id: \.self) { kind in
                ChoiceRow(title: kind.title, count: model.counts[kind], isChosen: model.kind == kind) { model.kind = kind }
                    .disabled(model.counts[kind] == 0)
            }
        }
    }

    private var parts: some View {
        Section {
            ChoiceRow(title: L("Everything in this deck"), isChosen: model.chosen.isEmpty) { model.chooseEverything() }
            ForEach(model.parts) { part in
                ChoiceRow(title: part.title, isChosen: model.chosen.contains(part.id)) { model.toggle(part) }
                    .accessibilityIdentifier("choice.part")
            }
        } header: {
            Text("From", bundle: .module)
        } footer: {
            Text("You can choose more than one.", bundle: .module)
        }
    }

    private var how: some View {
        Section {
            Picker(L("How Many"), selection: $model.limit) {
                Text("All", bundle: .module).tag(Int?.none)
                ForEach(StudyChoiceModel.limits, id: \.self) { Text($0, format: .number).tag(Int?.some($0)) }
            }
            Picker(L("Order"), selection: $model.order) {
                Text("As in the deck", bundle: .module).tag(StudyRound.Order.made)
                Text("Mixed", bundle: .module).tag(StudyRound.Order.mixed)
                Text("Weakest first", bundle: .module).tag(StudyRound.Order.weakest)
            }
            .accessibilityIdentifier("choice.order")
            Toggle(L("Only Practise"), isOn: $model.onlyPractises)
                .accessibilityIdentifier("choice.practise")
        } footer: {
            Text(model.onlyPractises
                ? L("Your answers change nothing. You can go through the same cards as often as you like.")
                : L("Your answers count, and every card gets its next date from them."))
        }
    }

    private var start: some View {
        Button {
            Task { if let round = await model.start() { onStart(round) } }
        } label: {
            Text("Study \(model.count) Cards", bundle: .module).frame(maxWidth: .infinity)
        }
        .buttonStyle(.amgiProminent)
        .controlSize(.large)
        .disabled(model.count == 0 || model.isWorking)
        .accessibilityIdentifier("choice.start")
        .padding(.horizontal, AmgiSpacing.cardInset)
        .padding(.vertical, AmgiSpacing.md)
        .background(palette.background)
    }
}

/// One of several things, with how many cards it has.
struct ChoiceRow: View {
    let title: String
    var count: Int?
    let isChosen: Bool
    let action: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: AmgiSpacing.md) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isChosen ? palette.accent : palette.textTertiary)
                Text(title).foregroundStyle(isEnabled ? palette.textPrimary : palette.textTertiary)
                Spacer(minLength: AmgiSpacing.sm)
                if let count { Text(count, format: .number).foregroundStyle(palette.textSecondary) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

#if DEBUG
#Preview {
    StudyChoiceSheet(deck: .sample) { _ in }
}
#endif
