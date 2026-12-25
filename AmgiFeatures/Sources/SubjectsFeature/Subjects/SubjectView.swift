//
//  SubjectView.swift
//  SubjectsFeature
//

import AnkiClients
package import AnkiKit
import AppShared
import DecksFeature
import Dependencies
package import SwiftUI
import Theme
import UI
import UniformTypeIdentifiers

/// One folder: its files, and its cards.
package struct SubjectView: View {
    private enum Part: Hashable { case files, cards }

    private let subject: Subject
    private let store: FolderStore
    private let onStudy: (DeckID) -> Void
    private let onShowCards: (DeckInfo) -> Void

    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.collectionStore) private var collection
    @State private var part = Part.files
    @State private var contents = SubjectContents()
    @State private var deck: DeckTreeNode?
    @State private var hasLoadedDeck = false
    @State private var opened: OpenedFile?
    @State private var isAdding = false
    @State private var isNamingNote = false
    @State private var noteName = ""
    @State private var picksDeck = false
    @State private var deleted: SubjectFile?
    @State private var error: String?

    package init(
        subject: Subject, store: FolderStore,
        onStudy: @escaping (DeckID) -> Void, onShowCards: @escaping (DeckInfo) -> Void
    ) {
        self.subject = subject
        self.store = store
        self.onStudy = onStudy
        self.onShowCards = onShowCards
    }

    private var files: SubjectFiles { store.files }
    private var settings: SubjectSettings { store.settings(of: subject) }

    /// The deck changes with the settings and with every sync.
    private struct DeckKey: Equatable {
        let generation: Int
        let deckID: Int64?
    }

    package var body: some View {
        page
        .safeAreaInset(edge: .top, spacing: 0) { partPicker }
        .background(palette.background)
        .toolbar {
            if let deck, deck.counts.total > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { onStudy(deck.id) } label: {
                        Label(L("Study \(deck.counts.total)"), systemImage: "play.fill")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("subjects.study")
                }
            }
        }
        .onAppear(perform: load)
        .task(id: DeckKey(generation: collection.generation, deckID: settings.deckID)) { await loadDeck() }
        .onChange(of: scenePhase) { _, phase in
            // The Files app can add PDFs too.
            if phase == .active { load() }
        }
        .fileImporter(
            isPresented: $isAdding, allowedContentTypes: [.pdf, .folder], allowsMultipleSelection: true, onCompletion: add
        )
        .covers(with: $opened, onClose: load)
        .sheet(isPresented: $picksDeck) {
            DeckPickerSheet(title: L("Cards of This Folder")) { connect($0.id, name: $0.name) }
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

    // MARK: Parts

    private var partPicker: some View {
        Picker(L("Show"), selection: $part) {
            Text("Files", bundle: .module).tag(Part.files)
            Text("Cards", bundle: .module).tag(Part.cards)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 360)
        .padding(.vertical, AmgiSpacing.sm)
        .frame(maxWidth: .infinity)
        .background(palette.background)
        .accessibilityIdentifier("subjects.part")
    }

    @ViewBuilder
    private var page: some View {
        switch part {
        case .files:
            List {
                examSection
                documentSections
                noteSection
            }
            .groupedPage()
            .navigationTitle(subject.name)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { addMenu }
                ToolbarItem(placement: .topBarTrailing) { moreMenu }
            }
        case .cards:
            if let deck {
                DeckPage(deck: deck.asDeckInfo, title: subject.name, onStudy: onStudy, onShowCards: onShowCards)
                    .id(deck.id)
            } else {
                noCards.navigationTitle(subject.name)
            }
        }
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
                    Button(L("Take Deck Out"), systemImage: "minus.circle") {
                        store.change(subject) {
                            $0.deckID = nil
                            $0.deckName = nil
                        }
                    }
                }
            }
            FolderMenuItems(store: store, subject: subject)
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
        .accessibilityIdentifier("subjects.more")
    }

    @ViewBuilder
    private var examSection: some View {
        if let exam = settings.examDate, let short = ExamText.short(exam) {
            Section {
                Button { store.datingExam = subject } label: {
                    LabeledContent(short) {
                        Text(exam, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                    }
                    .foregroundStyle(palette.textPrimary)
                }
            }
            .groupedRows()
        }
    }

    // MARK: Cards

    @ViewBuilder
    private var noCards: some View {
        if hasLoadedDeck {
            ContentUnavailableView {
                Label(L("No Cards Yet"), systemImage: "rectangle.stack")
            } description: {
                Text("Open a slide and draw a loop to make a card, or take a deck you already have.", bundle: .module)
            } actions: {
                Button(L("Start a New Deck")) { Task { await createDeck() } }
                    .buttonStyle(.borderedProminent)
                Button(L("Choose Deck…")) { picksDeck = true }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func loadDeck() async {
        do {
            deck = HomeNumbers.deck(of: settings, in: try await collection.tree())
            hasLoadedDeck = true
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
            hasLoadedDeck = true
        }
    }

    private func connect(_ id: DeckID, name: String) {
        store.change(subject) {
            $0.deckID = id.rawValue
            $0.deckName = name
        }
    }

    /// "::" would make a deck inside another one.
    private func createDeck() async {
        let name = subject.name.replacingOccurrences(of: "::", with: "-")
        do {
            let created = try await deckClient.create(name)
            connect(created.id, name: name)
            collection.apply(created.changes)
        } catch {
            self.error = error.localizedDescription
        }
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
        store.load()
        contents = files.contents(of: subject)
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
        perform { opened = try store.open(file, of: subject) }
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
        perform { opened = try store.open(try files.createNote(noteName, in: subject), of: subject) }
    }

    private func delete(_ file: SubjectFile) {
        perform { try files.delete(file, of: subject) }
    }
}
