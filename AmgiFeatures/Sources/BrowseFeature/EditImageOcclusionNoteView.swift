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
    @Environment(\.scenePhase) private var scenePhase

    private let presentation: NoteEditorView.Presentation
    private let onSave: () -> Void

    init(noteId: NoteID, presentation: NoteEditorView.Presentation, onSave: @escaping () -> Void) {
        _model = State(initialValue: EditImageOcclusionModel(noteId: noteId))
        self.presentation = presentation
        self.onSave = onSave
    }

    var body: some View {
        EditImageOcclusionContent(
            model: model,
            onEditMasks: { showOcclusionEditor = true }
        )
        .navigationTitle(L("Edit Image Occlusion"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if presentation == .sheet {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) {
                        if model.hasUnsavedChanges { confirmsDiscard = true } else { dismiss() }
                    }
                    .amgiToolbarTextButton(tone: .neutral)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Save")) { save(thenDismiss: presentation == .sheet) }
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
        .interactiveDismissDisabled(presentation == .sheet && model.hasUnsavedChanges)
        .alert(L("Discard your changes?"), isPresented: $confirmsDiscard) {
            Button(L("Discard Changes"), role: .destructive) { dismiss() }
            Button(L("Keep Editing"), role: .cancel) {}
        }
        .task { await model.loadNote() }
        .onDisappear { if presentation == .page { save() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background, presentation == .page { save() }
        }
    }

    private func save(thenDismiss: Bool = false) {
        guard model.canSave else { return }
        // Captured: a page that saves on its way out is gone when this runs.
        let editor = model
        Task {
            guard await editor.save() else { return }
            onSave()
            if thenDismiss { dismiss() }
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
                title: L("Error"),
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
                    Text("Masks", bundle: .module)
                } footer: {
                    Text("Tap and drag to draw a mask. Drag handles to resize.", bundle: .module)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }

            Section(L("Content")) {
                TextField(L("Header"), text: $model.header)
                TextField(L("Extra info shown on the back"), text: $model.backExtra)
            }

            Section {
                TextField(L("Tags"), text: $model.tagsText)
            } header: {
                Text("Tags", bundle: .module)
            } footer: {
                Text("Space-separated", bundle: .module)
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
            .navigationTitle("Edit Image Occlusion")
            .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
#endif
