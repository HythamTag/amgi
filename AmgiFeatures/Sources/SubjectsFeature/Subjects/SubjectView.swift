//
//  SubjectView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// The PDFs, the notes and the deck of one subject.
struct SubjectView: View {
    /// What covers the screen.
    private enum Opened: Identifiable {
        case document(DocumentModel)
        case note(NoteModel)

        var id: ObjectIdentifier {
            switch self {
            case .document(let model): ObjectIdentifier(model)
            case .note(let model): ObjectIdentifier(model)
            }
        }
    }

    let subject: Subject
    let files: SubjectFiles
    let onStudy: (DeckID) -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @State private var contents = SubjectContents()
    @State private var settings = SubjectSettings()
    @State private var opened: Opened?
    @State private var isAdding = false
    @State private var isNamingNote = false
    @State private var noteName = ""
    @State private var picksDeck = false
    @State private var deleted: SubjectFile?
    @State private var error: String?

    var body: some View {
        List {
            deckSection
            documentSections
            noteSection
        }
        .groupedPage()
        .navigationTitle(subject.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { addMenu }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
        .onAppear(perform: load)
        .onChange(of: scenePhase) { _, phase in
            // The Files app can add PDFs too.
            if phase == .active { load() }
        }
        .fileImporter(
            isPresented: $isAdding, allowedContentTypes: [.pdf, .folder], allowsMultipleSelection: true, onCompletion: add
        )
        .fullScreenCover(item: $opened, onDismiss: load) { item in
            switch item {
            case .document(let model): DocumentView(model: model) { opened = nil }
            case .note(let model): NoteView(model: model) { opened = nil }
            }
        }
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Deck of This Subject")) { deck in
                change { $0 = SubjectSettings(deckID: deck.id.rawValue, deckName: deck.name) }
            }
        }
        .alert(L("New Note"), isPresented: $isNamingNote) {
            TextField(L("Name"), text: $noteName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Create"), action: createNote)
        }
        .alert(
            L("Delete “\(deleted?.name ?? "")”?"),
            isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }),
            presenting: deleted
        ) { file in
            Button(L("Delete"), role: .destructive) { delete(file) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in
            Text("Everything you wrote on it is deleted too. This can't be undone.", bundle: .module)
        }
        .subjectError($error)
    }

    // MARK: Toolbar

    private var addMenu: some View {
        Menu {
            Button(L("PDFs or a Folder…"), systemImage: "doc.badge.plus") { isAdding = true }
            Button(L("New Note…"), systemImage: "square.and.pencil", action: startNote)
        } label: {
            Label(L("Add"), systemImage: "plus")
        }
        .accessibilityIdentifier("subjects.add")
    }

    private var moreMenu: some View {
        Menu {
            Section {
                Button(L("Choose Deck…"), systemImage: "rectangle.stack") { picksDeck = true }
                if settings.deckID != nil {
                    Button(L("Remove Deck"), systemImage: "minus.circle") { change { $0 = SubjectSettings() } }
                }
            }
            Section {
                Button(L("Rename Subject…"), systemImage: "pencil", action: onRename)
                Button(L("Delete Subject…"), systemImage: "trash", role: .destructive, action: onDelete)
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("subjects.more")
    }

    // MARK: Deck

    private var deckSection: some View {
        Section {
            if let id = settings.deckID {
                Button { onStudy(DeckID(id)) } label: {
                    row(settings.deckName?.components(separatedBy: "::").last ?? L("Deck"), detail: L("Study now"), symbol: "rectangle.stack")
                }
            } else {
                Button { picksDeck = true } label: {
                    row(L("Choose Deck…"), detail: nil, symbol: "rectangle.stack.badge.plus")
                }
            }
        } header: {
            Text("Cards", bundle: .module)
        }
        .groupedRows()
    }

    // MARK: Documents

    @ViewBuilder
    private var documentSections: some View {
        if contents.documents.isEmpty {
            Section {
                Button { isAdding = true } label: {
                    row(L("Add PDFs or a Folder…"), detail: nil, symbol: "doc.badge.plus")
                }
            } header: {
                Text("PDFs", bundle: .module)
            } footer: {
                Text("Amgi works on its own copy. What you write is kept beside the PDF and never changes it.", bundle: .module)
            }
            .groupedRows()
        }
        ForEach(contents.folders, id: \.self) { folder in
            Section {
                ForEach(contents.documents.filter { $0.folder == folder }) { file in
                    fileRow(file, symbol: "doc.richtext", detail: derivations(of: file))
                }
            } header: {
                Text(folder.isEmpty ? L("PDFs") : folder.replacingOccurrences(of: "/", with: " › "))
            }
            .groupedRows()
        }
    }

    private func derivations(of file: SubjectFile) -> String? {
        let count = files.writing(on: file, of: subject).loadIndex().derivations.count
        return count == 0 ? nil : L("\(count) derivations")
    }

    // MARK: Notes

    private var noteSection: some View {
        Section {
            ForEach(contents.notes) { fileRow($0, symbol: "square.and.pencil", detail: nil) }
            if contents.notes.isEmpty {
                Button(action: startNote) { row(L("New Note…"), detail: nil, symbol: "plus") }
            }
        } header: {
            Text("Notes", bundle: .module)
        }
        .groupedRows()
    }

    // MARK: Rows

    private func fileRow(_ file: SubjectFile, symbol: String, detail: String?) -> some View {
        Button { show(file) } label: { row(file.name, detail: detail, symbol: symbol) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(L("Delete"), systemImage: "trash", role: .destructive) { deleted = file }
            }
            .contextMenu {
                Button(L("Delete…"), systemImage: "trash", role: .destructive) { deleted = file }
            }
    }

    private func row(_ title: String, detail: String?, symbol: String) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            Image(systemName: symbol)
                .foregroundStyle(palette.accent)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(title)
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                if let detail {
                    Text(detail)
                        .amgiFont(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }

    // MARK: Actions

    private func load() {
        contents = files.contents(of: subject)
        settings = files.settings(of: subject)
    }

    /// Runs a change on disk, then shows what is there now.
    private func perform(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            self.error = error.localizedDescription
        }
        load()
    }

    private func show(_ file: SubjectFile) {
        perform {
            opened = file.url.pathExtension.lowercased() == SubjectFiles.noteExtension
                ? .note(try NoteModel(file: file))
                : .document(DocumentModel(
                    file: file, folder: files.writing(on: file, of: subject), deckID: settings.deckID.map { DeckID($0) }
                ))
        }
    }

    private func add(_ result: Result<[URL], any Error>) {
        perform {
            var failure: (any Error)?
            for url in try result.get() {
                do { try files.add(url, to: subject) } catch { failure = error }
            }
            if let failure { throw failure }
        }
    }

    private func startNote() {
        noteName = ""
        isNamingNote = true
    }

    private func createNote() {
        perform { opened = .note(try NoteModel(file: try files.createNote(noteName, in: subject))) }
    }

    private func change(_ edit: (inout SubjectSettings) -> Void) {
        perform {
            var new = settings
            edit(&new)
            try files.save(new, of: subject)
        }
    }

    private func delete(_ file: SubjectFile) {
        perform { try files.delete(file, of: subject) }
    }
}
