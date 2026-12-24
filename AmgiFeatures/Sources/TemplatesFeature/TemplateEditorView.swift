package import SwiftUI
import AppCore
import Theme
import UI
package import AnkiKit
import Sharing
import SwiftUINavigation

/// Edits the front, back and CSS of a card template, with a preview.
package struct TemplateEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    let notetypeId: NotetypeID
    let previewNoteId: NoteID?
    let initialTemplateIndex: Int
    let mode: TemplateEditorMode
    var onSaved: (@Sendable () async -> Void)? = nil

    @Shared(.appStorage(CodeEditorPreferences.Keys.fontSize))
    private var fontSize: Double = CodeEditorPreferences.defaultFontSize
    @Shared(.appStorage(CodeEditorPreferences.Keys.fontFamily))
    private var fontFamilyRaw: String = CodeEditorPreferences.defaultFontFamily

    @State private var model = TemplateEditorModel()
    @State private var destination: TemplateEditorDestination?
    @State private var tab: TemplateEditorTab = .front

    package init(
        notetypeId: NotetypeID,
        previewNoteId: NoteID? = nil,
        initialTemplateIndex: Int,
        mode: TemplateEditorMode,
        onSaved: (@Sendable () async -> Void)? = nil
    ) {
        self.notetypeId = notetypeId
        self.previewNoteId = previewNoteId
        self.initialTemplateIndex = initialTemplateIndex
        self.mode = mode
        self.onSaved = onSaved
    }

    package var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
                .navigationTitle(model.template?.name ?? L("Edit template"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbarContent }
                .task { await model.loadNotetype(notetypeId: notetypeId, preferred: initialTemplateIndex) }
        }
        .presentationSizing(.page)
        .interactiveDismissDisabled(model.hasUnsavedChanges || model.isSaving)
        .modifier(TemplateEditorPresentations(destination: $destination, onDiscard: { dismiss() }) {
            TemplatePreviewSheet(
                notetype: model.notetype,
                templateIndex: model.selectedTemplateIndex,
                loadSampleFields: {
                    try await model.loadSampleFields(notetypeId: notetypeId, previewNoteId: previewNoteId)
                }
            )
        })
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading {
            ProgressView()
        } else if let loadError = model.loadError {
            ContentUnavailableView(
                L("Could not load templates"),
                systemImage: "exclamationmark.triangle",
                description: Text(loadError)
            )
        } else {
            editor
        }
    }

    private var editor: some View {
        VStack(spacing: AmgiSpacing.md) {
            Picker(L("Template Editor"), selection: $tab) {
                ForEach(TemplateEditorTab.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            if let issue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            TemplateSourceEditor(
                text: Binding { model.source(of: tab) } set: { model.setSource($0, of: tab) },
                fieldNames: tab == .css ? [] : model.notetype.fields.map(\.name),
                snippets: tab.snippets,
                fontSize: fontSize,
                fontFamilyRaw: fontFamilyRaw
            )
            // Each text has its own cursor and its own undo steps.
            .id("\(model.selectedTemplateIndex) \(tab)")
            .padding(.horizontal, AmgiSpacing.md)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: AmgiRadius.card, style: .continuous))
        }
        .padding(AmgiSpacing.lg)
    }

    private var issue: String? { templateValidationMessage(for: model.notetype) }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Cancel")) {
                if model.hasUnsavedChanges { destination = .discardChanges } else { dismiss() }
            }
            .disabled(model.isSaving)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if mode.allowsTemplateSelection, model.notetype.templates.count > 1 {
                Menu(L("Card Templates"), systemImage: "rectangle.stack") {
                    Picker(L("Card Templates"), selection: $model.selectedTemplateIndex) {
                        ForEach(Array(model.notetype.templates.enumerated()), id: \.offset) { index, template in
                            Text(template.name).tag(index)
                        }
                    }
                }
            }
            Button(L("Preview"), systemImage: "eye") { destination = .preview }
                .disabled(model.template == nil)
        }
        ToolbarItem(placement: .confirmationAction) {
            if model.isSaving {
                ProgressView()
            } else {
                Button(L("Save")) { save() }
                    .disabled(!model.hasUnsavedChanges || issue != nil)
            }
        }
    }

    private func save() {
        Task {
            if let reason = await model.saveTemplate(onSaved: onSaved) {
                destination = .saveError(reason)
            } else {
                dismiss()
            }
        }
    }
}

private struct TemplateEditorPresentations<Preview: View>: ViewModifier {
    @Binding var destination: TemplateEditorDestination?
    let onDiscard: () -> Void
    @ViewBuilder let preview: () -> Preview

    func body(content: Content) -> some View {
        content
            .alert(
                L("Save failed"),
                isPresented: Binding($destination.saveError),
                presenting: destination?.saveError
            ) { _ in
                Button(L("OK"), role: .cancel) {}
            } message: { reason in
                Text(reason)
            }
            .alert(L("Unsaved changes"), isPresented: $destination.discardChanges) {
                Button(L("Discard"), role: .destructive) { onDiscard() }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text("You have unsaved changes. Discard them?", bundle: .module)
            }
            .sheet(isPresented: $destination.preview) { preview() }
    }
}
