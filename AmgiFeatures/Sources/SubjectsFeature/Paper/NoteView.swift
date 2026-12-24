//
//  NoteView.swift
//  SubjectsFeature
//

import AppShared
import Foundation
import Observation
import PencilKit
import Sharing
import SwiftUI
import Theme
import UI

/// A handwritten note: one file, one long page.
@Observable @MainActor
final class NoteModel: Identifiable {
    let file: SubjectFile
    let tools = WritingTools()
    var saveError: String?

    @ObservationIgnored private(set) var drawing = PKDrawing()
    @ObservationIgnored private var isUnsaved = false
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(file: SubjectFile) throws {
        self.file = file
        let data = try Data(contentsOf: file.url)
        // A new note is an empty file.
        if !data.isEmpty { drawing = try PKDrawing(data: data) }
    }

    func record(_ drawing: PKDrawing) {
        self.drawing = drawing
        isUnsaved = true
        guard saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saving?.cancel()
        saving = nil
        guard isUnsaved else { return }
        do {
            try drawing.dataRepresentation().write(to: file.url, options: .atomic)
            isUnsaved = false
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    func export() async throws -> URL {
        let drawing = drawing
        let end = drawing.strokes.isEmpty ? 0 : drawing.bounds.maxY + 60
        let size = CGSize(width: DocumentExport.sheet.width, height: max(end, DocumentExport.sheet.height))
        let page = DocumentExport.Page(slide: nil, size: size, ink: drawing.dataRepresentation())
        let job = DocumentExport(document: nil, name: file.name, pages: [page])
        return try await Task.detached(priority: .userInitiated) { try job.write() }.value
    }
}

struct NoteView: View {
    private struct Exported: Identifiable {
        let url: URL
        var id: URL { url }
    }

    let model: NoteModel
    let onClose: () -> Void

    @Shared(.appStorage("subjects.notePattern")) private var patternRaw: String = PaperPattern.lines.rawValue
    @State private var exported: Exported?

    @Environment(\.scenePhase) private var scenePhase

    init(model: NoteModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    var body: some View {
        NavigationStack {
            PaperCanvas(
                drawing: model.drawing, tools: model.tools, pattern: PaperPattern(rawValue: patternRaw) ?? .lines,
                onChange: { [model] in model.record($0) }
            )
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(model.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { model.save() }
        }
        .onDisappear { model.save() }
        .sheet(item: $exported) { ShareSheet(items: [$0.url]) }
        .alert(L("Couldn't save your writing"), isPresented: Binding(
            get: { model.saveError != nil }, set: { if !$0 { model.saveError = nil } }
        )) {
            Button(L("Try Again")) { model.save() }
            Button(L("Cancel"), role: .cancel) {}
        } message: {
            Text(model.saveError ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(L("Close"), systemImage: "xmark") {
                model.save()
                onClose()
            }
            .labelStyle(.iconOnly)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button(L("Undo"), systemImage: "arrow.uturn.backward") { model.tools.undo() }
            Button(L("Pens"), systemImage: model.tools.showsPalette ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle") {
                model.tools.togglePalette()
            }
            Menu {
                Picker(L("Paper"), selection: Binding(
                    get: { patternRaw }, set: { new in $patternRaw.withLock { $0 = new } }
                )) {
                    ForEach(PaperPattern.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Button(L("Redo"), systemImage: "arrow.uturn.forward") { model.tools.redo() }
                Toggle(isOn: Binding(get: { model.tools.allowsFinger }, set: { model.tools.setAllowsFinger($0) })) {
                    Label(L("Draw with Finger"), systemImage: "hand.draw")
                }
                Button(L("Share as PDF…"), systemImage: "square.and.arrow.up") {
                    Task {
                        do {
                            exported = Exported(url: try await model.export())
                        } catch {
                            model.saveError = error.localizedDescription
                        }
                    }
                }
            } label: {
                Label(L("More"), systemImage: "ellipsis")
            }
        }
    }
}
