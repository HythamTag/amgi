//
//  EditImageOcclusionNoteView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 29.04.2026.
//

#if canImport(UIKit)
import SwiftUI
import AnkiKit
import Theme
import UI

// MARK: - EditImageOcclusionNoteView

/// Edit Image Occlusion container: owns the (optional) navigation wrapper,
/// the toolbar, and the occlusion-editor cover, and drives an
/// `EditImageOcclusionModel` for the note fetch + update. The form is
/// `EditImageOcclusionContent`, bound to the model.
struct EditImageOcclusionNoteView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: EditImageOcclusionModel
    @State private var showOcclusionEditor = false
    @State private var confirmsDiscard = false

    private let onSave: () -> Void

    init(noteId: NoteID, onSave: @escaping () -> Void) {
        _model = State(initialValue: EditImageOcclusionModel(noteId: noteId))
        self.onSave = onSave
    }

    var body: some View {
        EditImageOcclusionContent(
            model: model,
            onEditMasks: { showOcclusionEditor = true }
        )
        .navigationTitle(L("Edit Card"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L("Cancel")) {
                    if model.hasUnsavedChanges { confirmsDiscard = true } else { dismiss() }
                }
                .amgiToolbarTextButton(tone: .neutral)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Save")) { save() }
                .amgiToolbarTextButton()
                .disabled(!model.canSave)
                .overlay { if model.isSaving { ProgressView().scaleEffect(0.7) } }
            }
        }
        .fullScreenCover(isPresented: $showOcclusionEditor) {
            if let uiImage = model.uiImage {
                NavigationStack {
                    ImageOcclusionWorkspaceView(
                        title: L("Edit"),
                        image: uiImage,
                        initialMasks: model.masks
                    ) { updatedMasks in
                        model.masks = updatedMasks
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.hasUnsavedChanges)
        .alert(L("Discard your changes?"), isPresented: $confirmsDiscard) {
            Button(L("Discard Changes"), role: .destructive) { dismiss() }
            Button(L("Keep Editing"), role: .cancel) {}
        }
        .task { await model.loadNote() }
    }

    private func save() {
        guard model.canSave else { return }
        Task {
            guard await model.save() else { return }
            onSave()
            dismiss()
        }
    }
}

// MARK: - EditImageOcclusionContent

/// The Edit Image Occlusion form: loading/error states, the mask summary,
/// and the content + tags fields. Bound to an `EditImageOcclusionModel`;
/// owns no I/O, so it renders in a `#Preview` from a seeded model.
struct EditImageOcclusionContent: View {
    @Bindable var model: EditImageOcclusionModel
    let onEditMasks: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        if model.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = model.loadError {
            AmgiStatusMessageView(
                title: L("That didn't work"),
                message: err,
                systemImage: "exclamationmark.triangle",
                tone: .warning
            )
        } else {
            form
        }
    }

    private var form: some View {
        Form {
            if let img = model.uiImage {
                Section {
                    ImageOcclusionMaskSummaryCard(image: img, masks: model.masks) {
                        onEditMasks()
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                } header: {
                    Text("Hidden Parts", bundle: .module)
                } footer: {
                    Text("Draw over what you want to be asked. Drag the corners to change its size.", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }

            Section(L("Words")) {
                TextField(L("Above the Picture"), text: $model.header)
                TextField(L("Extra info shown on the back"), text: $model.backExtra)
            }

            Section {
                TextField(L("Tags"), text: $model.tagsText)
            } header: {
                Text("Tags", bundle: .module)
            } footer: {
                Text("With a space between two tags", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }

            if let err = model.saveError {
                Section {
                    Text(err)
                        .amgiStatusText(.danger, font: .caption)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(palette.background)
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    // The loaded-without-image state — seeded content/tags, no UIImage so the
    // mask section stays hidden. Renders without a backend.
    let model = EditImageOcclusionModel(noteId: NoteID(1))
    model.isLoading = false
    model.header = "Diagram of the heart"
    model.backExtra = "The left ventricle pumps oxygenated blood to the body."
    model.tagsText = "anatomy biology"
    return NavigationStack {
        EditImageOcclusionContent(model: model, onEditMasks: {})
            .navigationTitle("Edit Card")
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
#endif
