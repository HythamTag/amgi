//
//  NoteEditorView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import AnkiKit
import AppShared
package import SwiftUI
import Theme
import UI

/// Changes a card: the card itself, its code, and how it was before. Always
/// in a sheet: Cancel and Save, and closing asks before losing text.
package struct NoteEditorView: View {
    private enum Part: Hashable {
        case card, code, before
    }

    @State private var model: NoteEditorModel
    @State private var page = CardEditorPage()
    @State private var part = Part.card
    @State private var confirmsDiscard = false
    @Environment(\.dismiss) private var dismiss

    private let note: NoteRecord
    private let onSave: () -> Void

    package init(note: NoteRecord, onSave: @escaping () -> Void) {
        _model = State(initialValue: NoteEditorModel(note: note))
        self.note = note
        self.onSave = onSave
    }

    package var body: some View {
        content
            .navigationTitle(L("Edit Card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .interactiveDismissDisabled(model.hasUnsavedChanges)
            .task { if model.revision == 0 { await model.loadNote() } }
            .onAppear { page.onInput = { [model] field, html in model[fieldAt: field] = html } }
            .onChange(of: model.revision) { showFields() }
            .alert(
                L("Couldn't Save the Card"),
                isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
                presenting: model.errorMessage
            ) { _ in
                Button(L("OK"), role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch part {
        case .card:
            CardEditor(page: page, isCloze: model.notetype?.config.kind == .cloze) {
                EmptyView()
            } details: {
                NoteDetails(model: model)
            }
            .onAppear(perform: showFields)
        case .code:
            CardCodeView(model: model)
        case .before:
            NoteVersionsView(model: model) { show(.card) }
        }
    }

    private func showFields() {
        page.show(names: model.fieldNames, values: model.fieldValues, css: model.notetype?.config.css ?? "")
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Cancel")) {
                if model.hasUnsavedChanges { confirmsDiscard = true } else { dismiss() }
            }
            .confirmationDialog(L("Discard your changes?"), isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button(L("Discard Changes"), role: .destructive) { dismiss() }
                Button(L("Keep Editing"), role: .cancel) {}
            }
        }
        ToolbarItem(placement: .principal) {
            Picker(L("View"), selection: Binding(get: { part }, set: { show($0) })) {
                Text("Card", bundle: .module).tag(Part.card)
                Text("Code", bundle: .module).tag(Part.code)
                Text("Before", bundle: .module).tag(Part.before)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityIdentifier("editor.part")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(L("Save"), action: save)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.isSaving || !model.hasUnsavedChanges)
                .accessibilityIdentifier("editor.save")
        }
    }

    private func show(_ next: Part) {
        Task {
            if part == .card { await page.finish() }
            part = next
        }
    }

    private func save() {
        Task {
            if part == .card { await page.finish() }
            guard await model.save() else { return }
            onSave()
            dismiss()
        }
    }
}

// MARK: - NoteDetails

/// What belongs to the card but is not on it: deck, tags, and its date.
struct NoteDetails: View {
    @Bindable var model: NoteEditorModel
    @State private var picksDeck = false

    var body: some View {
        Form {
            Group {
                Section {
                    Button { picksDeck = true } label: {
                        LabeledContent(L("Deck")) {
                            Text(DeckInfo.title(of: model.newDeck?.name ?? model.deckName ?? ""))
                        }
                    }
                    .buttonStyle(.plain)
                }
                TagsSection(tags: $model.tags)
                Section {
                    if let status = model.status {
                        LabeledContent(L("Now")) { Text(status.text(isPaused: false)) }
                    }
                    Picker(L("After Saving"), selection: $model.afterSaving) {
                        ForEach(NoteEditorModel.AfterSaving.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } header: {
                    Text("Date", bundle: .module)
                } footer: {
                    Text("Did you correct a mistake? Then let the card ask you again today.", bundle: .module)
                }
            }
            .groupedRows()
        }
        .groupedPage()
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Move to Deck")) { model.newDeck = $0 }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    NavigationStack {
        NoteEditorView(note: NoteRecord(
            id: NoteID(1), guid: "g1", mid: NotetypeID(1), mod: 0, flds: "Question\u{1f}Answer", sfld: "", csum: 0
        )) {}
    }
}
#endif
