//
//  UnsortedView.swift
//  SubjectsFeature
//

package import AnkiKit
import AppShared
import Handwriting
import PencilKit
package import SwiftUI
import Theme
import UIKit

/// The quick notes that still wait for a folder.
package struct UnsortedView: View {
    private let store: FolderStore
    private let onStudy: (DeckID) -> Void

    @Environment(\.palette) private var palette
    @State private var opened: DocumentModel?
    @State private var cardMaker: CardMakerModel?
    @State private var writes = false
    /// It opens when the sheet is gone: only one thing can cover the screen.
    @State private var made: DocumentModel?
    @State private var renamed: SubjectFile?
    @State private var newName = ""
    @State private var error: String?
    /// The pictures are drawn again after a note was open.
    @State private var version = 0

    package init(store: FolderStore, onStudy: @escaping (DeckID) -> Void) {
        self.store = store
        self.onStudy = onStudy
    }

    private var place: Subject { store.files.unsorted }

    package var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: AmgiSpacing.lg, alignment: .top)], spacing: AmgiSpacing.lg) {
                ForEach(store.unsorted) { tile($0) }
            }
            .padding(AmgiSpacing.xl)
            .frame(maxWidth: 1200)
            .frame(maxWidth: .infinity)
        }
        .background(palette.background)
        .overlay {
            if store.unsorted.isEmpty {
                ContentUnavailableView {
                    Label(L("Nothing Here"), systemImage: "tray")
                } description: {
                    Text("Quick notes wait here until you give them a folder.", bundle: .module)
                } actions: {
                    Button(L("Quick Note")) { writes = true }.buttonStyle(.amgiProminent)
                }
            }
        }
        .navigationTitle(L("Not Sorted"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Quick Note"), systemImage: "square.and.pencil") { writes = true }
                    .accessibilityIdentifier("quick.new")
            }
        }
        .onAppear { store.load() }
        .covers(with: $opened, onClose: reload, onStudy: onStudy)
        .sheet(isPresented: $writes, onDismiss: wrote) { QuickNoteSheet(store: store) { made = $0 } }
        .sheet(item: $cardMaker) { CardMakerSheet(model: $0, tools: WritingTools()) { _ in } }
        .alert(
            L("Rename “\(renamed?.name ?? "")”"),
            isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }),
            presenting: renamed
        ) { file in
            TextField(L("Name"), text: $newName)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Rename")) { perform { try store.rename(file, to: newName, of: place) } }
        }
        .subjectError($error)
    }

    private func wrote() {
        reload()
        if let made { opened = made }
        made = nil
    }

    // MARK: Notes

    private func tile(_ file: SubjectFile) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { perform { opened = try store.open(file, of: place) } } label: {
                VStack(alignment: .leading, spacing: 0) {
                    NotePicture(file: file, folder: store.files.writing(on: file, of: place), version: version)
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text(file.name)
                            .amgiFont(.bodyEmphasis)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Text(store.files.changed(file), format: .relative(presentation: .named))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                    .padding(AmgiSpacing.md)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("quick.note")
            HStack(spacing: AmgiSpacing.sm) {
                Menu {
                    MoveItems(store: store, file: file, from: place, onError: { error = $0 })
                } label: {
                    Label(L("Move…"), systemImage: "folder").frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("quick.move")
                if file.isNotebook {
                    Button { makeCard(of: file) } label: {
                        Label(L("New Card…"), systemImage: "rectangle.stack.badge.plus").frame(maxWidth: .infinity)
                    }
                }
                MoreMenu(for: file.name) { others(file) }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .lineLimit(1)
            .padding([.horizontal, .bottom], AmgiSpacing.md)
        }
        .background(palette.surfaceElevated)
        .clipShape(.rect(cornerRadius: AmgiRadius.inset))
        .contextMenu { others(file) }
    }

    @ViewBuilder
    private func others(_ file: SubjectFile) -> some View {
        Button(L("Rename…"), systemImage: "pencil") {
            newName = file.name
            renamed = file
        }
        Button(L("Delete"), systemImage: "trash", role: .destructive) { store.delete(file, of: place) }
    }

    /// The writing is the answer; the question is typed.
    private func makeCard(of file: SubjectFile) {
        perform {
            let model = try store.document(file, of: place)
            let ink = model.drawing(for: model.key(of: 0))
            let words = model.index.items.compactMap(\.text)
            cardMaker = ink.strokes.isEmpty && !words.isEmpty
                ? CardMakerModel(deckID: nil, words: TypedText(lines: words.flatMap(\.lines))) : CardMakerModel(deckID: nil, ink: ink)
        }
    }

    private func perform(_ work: () throws -> Void) {
        do {
            try work()
        } catch {
            self.error = error.localizedDescription
        }
        store.load()
    }

    private func reload() {
        version += 1
        store.load()
    }
}

/// Only what is written, large enough to read.
private struct NotePicture: View {
    let file: SubjectFile
    let folder: WritingFolder
    let version: Int

    @Environment(\.palette) private var palette
    @State private var picture: UIImage?

    private struct Key: Equatable {
        let file: String
        let version: Int
    }

    var body: some View {
        Group {
            if let picture {
                Image(uiImage: picture).resizable().scaledToFit().padding(AmgiSpacing.sm)
            } else {
                Image(systemName: "note.text")
                    .amgiFont(.displayHero)
                    .foregroundStyle(palette.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 130)
        // As on paper, whatever the theme.
        .background(Color(uiColor: .white))
        .accessibilityHidden(true)
        .task(id: Key(file: file.id, version: version)) {
            let renderer = PageRenderer(isForTile: true)
            picture = file.isNotebook
                ? await renderer.content(of: file, in: folder, pixels: 700) : await renderer.firstPage(of: file.url, pixels: 700)
        }
    }
}

/// The folders that a file can go to.
struct MoveItems: View {
    let store: FolderStore
    let file: SubjectFile
    let from: Subject
    let onError: (String) -> Void

    var body: some View {
        ForEach(store.subjects.filter { $0.id != from.id }) { subject in
            Button(subject.name, systemImage: "folder") {
                do {
                    _ = try store.move(file, from: from, to: subject)
                } catch {
                    onError(error.localizedDescription)
                }
                store.load()
            }
        }
        Button(L("New Folder…"), systemImage: "folder.badge.plus") { store.startNew() }
    }
}
