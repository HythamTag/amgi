//
//  AddNoteView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 30.03.2026.
//

package import SwiftUI
package import AnkiKit
import AppShared
import Theme
import UI
#if canImport(UIKit)
import UIKit
#endif

/// Adds new cards, one after the other, in the same editor that changes them.
/// Owns the sheet's toolbar and dismissal; `AddNoteModel` loads and saves.
package struct AddNoteView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var model: AddNoteModel
    @State private var page = CardEditorPage()
    @State private var showDiscardConfirm = false
    @Environment(\.scenePhase) private var scenePhase
    #if canImport(UIKit)
    @State private var recorder = VoiceRecorder()
    #endif
    let onSave: () -> Void

    package init(
        preselectedDeckId: DeckID? = nil,
        initialDraft: AddNoteDraft? = nil,
        onSave: @escaping () -> Void
    ) {
        let resolved = preselectedDeckId ?? initialDraft?.deckID.map { DeckID($0) }
        _model = State(initialValue: AddNoteModel(preselectedDeckId: resolved, initialDraft: initialDraft))
        self.onSave = onSave
    }

    package var body: some View {
        NavigationStack {
            content
                .navigationTitle(L("New Card"))
                .navigationBarTitleDisplayMode(.inline)
                .interactiveDismissDisabled(model.hasUnsavedChanges || recordingActive || model.isSaving)
                .alert(
                    L("Discard this card?"),
                    isPresented: $showDiscardConfirm
                ) {
                    Button(L("Discard"), role: .destructive) {
                        #if canImport(UIKit)
                        recorder.cancel()
                        #endif
                        model.discardAudio()
                        dismiss()
                    }
                    Button(L("Cancel"), role: .cancel) {}
                } message: {
                    Text("The card isn't added yet. Your text and recordings would be lost.", bundle: .module)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(model.addedCount > 0 ? L("Done") : L("Cancel")) {
                            if model.hasUnsavedChanges || recordingActive {
                                showDiscardConfirm = true
                            } else {
                                dismiss()
                            }
                        }
                        .disabled(model.isSaving)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("Add")) {
                            finishRecording()
                            Task {
                                await page.finish()
                                if await model.save() {
                                    onSave()
                                    model.startNextNote()
                                }
                            }
                        }
                        .disabled(model.isSaving || (!model.canAdd && !recordingActive) || recordingStarting)
                    }
                }
                .task { await model.loadData() }
                .onAppear { page.onInput = { [model] field, html in model[fieldAt: field] = html } }
                .onChange(of: model.revision) { showFields() }
                .sensoryFeedback(.success, trigger: model.addedCount)
                .onChange(of: scenePhase) {
                    if scenePhase != .active { finishRecording() }
                    #if canImport(UIKit)
                    if scenePhase == .background { recorder.cancel() }
                    #endif
                }
                .onDisappear {
                    #if canImport(UIKit)
                    recorder.cancel()
                    #endif
                    model.discardAudio()
                }
        }
        .presentationSizing(.page)
    }

    private func showFields() {
        page.show(names: model.fieldNames, values: model.fieldValues, css: model.notetype?.config.css ?? "")
    }

    private var editor: some View {
        CardEditor(page: page, isCloze: model.notetype?.config.kind == .cloze) {
            #if canImport(UIKit)
            let field = page.activeField ?? 0
            NoteVoiceRecordButton(recorder: recorder, fieldIndex: recorder.recordingFieldIndex ?? field) { clip in
                model.attachAudio(clip.url, toField: clip.fieldIndex)
            }
            .frame(minWidth: 44, minHeight: 44)
            .disabled(model.isSaving || model.fieldNames.isEmpty)
            #endif
        } details: {
            #if canImport(UIKit)
            AddNoteDetails(model: model, recorder: recorder)
            #else
            AddNoteDetails(model: model)
            #endif
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.danger)
                    .padding(AmgiSpacing.md)
                    .frame(maxWidth: .infinity)
                    .background(palette.surface)
            }
        }
    }
}

extension AddNoteView {
    @ViewBuilder
    private var content: some View {
        #if canImport(UIKit)
        editor
            .alert(L("Microphone access is off"), isPresented: Binding(
                get: { recorder.failure == .permissionDenied },
                set: { if !$0 { recorder.failure = nil } }
            )) {
                Button(L("Open Settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(L("Cancel"), role: .cancel) {}
            } message: {
                Text("Allow microphone access in Settings to record audio onto cards.", bundle: .module)
            }
            .alert(L("Recording could not start"), isPresented: Binding(
                get: { recorder.failure == .couldNotStart },
                set: { if !$0 { recorder.failure = nil } }
            )) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text("Please try recording again.", bundle: .module)
            }
            .alert(L("Recording ended"), isPresented: Binding(
                get: { recorder.failure == .endedEarly },
                set: { if !$0 { recorder.failure = nil } }
            )) {
                Button(L("OK"), role: .cancel) {}
            } message: {
                Text("Recording was interrupted or reached the 10-minute limit. The clip so far was kept.", bundle: .module)
            }
            .onAppear {
                recorder.onEndedEarly = { model.attachAudio($0.url, toField: $0.fieldIndex) }
            }
        #else
        editor
        #endif
    }

    private var recordingActive: Bool {
        #if canImport(UIKit)
        recorder.isRecording
        #else
        false
        #endif
    }

    private var recordingStarting: Bool {
        #if canImport(UIKit)
        recorder.isStarting
        #else
        false
        #endif
    }

    private func finishRecording() {
        #if canImport(UIKit)
        if let clip = recorder.stop() {
            model.attachAudio(clip.url, toField: clip.fieldIndex)
        }
        recorder.stopPlayback()
        #endif
    }
}

// MARK: - AddNoteDetails

/// Where the new card goes, and what it is.
struct AddNoteDetails: View {
    @Environment(\.palette) private var palette
    @Bindable var model: AddNoteModel
    #if canImport(UIKit)
    let recorder: VoiceRecorder
    #endif
    @State private var picksDeck = false

    var body: some View {
        Form {
            Group {
                Section {
                    Button { picksDeck = true } label: {
                        LabeledContent(L("Deck")) {
                            Text(model.decks.first { $0.id == model.selectedDeckId }?.title ?? "")
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("add.deck")
                    Picker(L("Type"), selection: $model.selectedNotetypeId) {
                        ForEach(model.notetypeNames, id: \.id) { entry in
                            Text(entry.name).tag(entry.id)
                        }
                    }
                    .disabled(model.isSaving || isRecording)
                    .onChange(of: model.selectedNotetypeId) {
                        Task { await model.loadFields() }
                    }
                } footer: {
                    if model.addedCount > 0 {
                        Text("\(model.addedCount) cards added", bundle: .module)
                    }
                }
                #if canImport(UIKit)
                if model.hasAudio { recordings }
                #endif
                TagsSection(tags: $model.tags)
            }
            .groupedRows()
        }
        .groupedPage()
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Deck")) { model.selectedDeckId = $0.id }
        }
    }

    #if canImport(UIKit)
    private var isRecording: Bool { recorder.isRecording || recorder.isStarting }

    private var recordings: some View {
        Section(L("Recordings")) {
            ForEach(Array(model.fieldAudio.enumerated()), id: \.offset) { field, clips in
                ForEach(Array(clips.enumerated()), id: \.element) { number, url in
                    NoteVoiceClipRow(
                        title: "\(CardEditorPage.title(of: model.fieldNames[field])) \(number + 1)",
                        isPlaying: recorder.playingURL == url,
                        onPlay: { recorder.togglePlayback(url) },
                        onDelete: {
                            if recorder.playingURL == url { recorder.stopPlayback() }
                            model.removeAudio(url, fromField: field)
                        }
                    )
                    .disabled(model.isSaving || isRecording)
                }
            }
        }
    }
    #else
    private var isRecording: Bool { false }
    #endif
}

// MARK: - Preview

#if DEBUG
#Preview {
    AddNoteView {}
}
#endif
