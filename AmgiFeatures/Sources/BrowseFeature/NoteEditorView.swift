//
//  NoteEditorView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import SwiftUI
package import AnkiKit
import Theme

/// Edit Note container: owns the toolbar and drives a `NoteEditorModel` for the
/// notetype lookup + note write. The form is `NoteEditorContent`, bound to the
/// model.
package struct NoteEditorView: View {
    package enum Presentation {
        /// A sheet: Cancel and Save, and closing asks before losing text.
        case sheet
        /// A pushed page or a split view's detail: changes are saved when the
        /// page is left, the way Notes and Contacts keep them.
        case page
    }

    @State private var model: NoteEditorModel
    @State private var confirmsDiscard = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    private let note: NoteRecord
    private let presentation: Presentation
    private let onSave: () -> Void

    package init(note: NoteRecord, presentation: Presentation = .page, onSave: @escaping () -> Void) {
        _model = State(initialValue: NoteEditorModel(note: note))
        self.note = note
        self.presentation = presentation
        self.onSave = onSave
    }

    package var body: some View {
        NoteEditorContent(model: model)
            .navigationTitle(L("Edit Note"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .interactiveDismissDisabled(presentation == .sheet && model.hasUnsavedChanges)
            .task { if model.fieldValues.isEmpty { await model.loadNote() } }
            .onChange(of: note) { Task { await model.noteChanged(note) } }
            .onDisappear { if presentation == .page { save() } }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background, presentation == .page { save() }
            }
            .alert(
                L("Couldn't Save the Note"),
                isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
                presenting: model.errorMessage
            ) { _ in
                Button(L("OK"), role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if presentation == .sheet {
            ToolbarItem(placement: .cancellationAction) {
                Button(L("Cancel")) {
                    if model.hasUnsavedChanges { confirmsDiscard = true } else { dismiss() }
                }
                .confirmationDialog(L("Discard your changes?"), isPresented: $confirmsDiscard, titleVisibility: .visible) {
                    Button(L("Discard Changes"), role: .destructive) { dismiss() }
                    Button(L("Keep Editing"), role: .cancel) {}
                }
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button(L("Save")) { save(thenDismiss: presentation == .sheet) }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.isSaving || !model.hasUnsavedChanges)
        }
    }

    private func save(thenDismiss: Bool = false) {
        guard model.hasUnsavedChanges else { return }
        // Captured: a page that saves on its way out is gone when this runs.
        let editor = model
        Task {
            guard await editor.save() else { return }
            onSave()
            if thenDismiss { dismiss() }
        }
    }
}

// MARK: - NoteEditorContent

/// The Edit Note form: the note-type's fields and a tags field. Bound to a
/// `NoteEditorModel`; owns no I/O, so it renders in a `#Preview` from a
/// seeded model.
struct NoteEditorContent: View {
    @Environment(\.palette) private var palette
    @Bindable var model: NoteEditorModel

    var body: some View {
        Form {
            Section(L("Fields")) {
                ForEach(Array(model.fieldNames.enumerated()), id: \.element) { index, name in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                        RichNoteFieldEditor(htmlText: $model[fieldAt: index])
                    }
                }
            }

            Section(L("Tags")) {
                TextField(L("Tags (space-separated)"), text: $model.tags)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    let model = NoteEditorModel(note: NoteRecord(
        id: NoteID(1), guid: "g1", mid: NotetypeID(1), mod: 0, flds: "", sfld: "", csum: 0
    ))
    model.fieldNames = ["Front", "Back"]
    model.fieldValues = ["안녕하세요", "Hello"]
    model.tags = "vocab korean"
    return NavigationStack {
        NoteEditorContent(model: model)
            .navigationTitle("Edit Note")
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
