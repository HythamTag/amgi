//
//  SearchView.swift
//  SubjectsFeature
//

package import AnkiKit
import AppShared
import BrowseFeature
package import DecksFeature
package import SwiftUI
import Theme
import UI

/// One search for everything.
package struct SearchView: View {
    private struct Key: Equatable {
        let text: String
        let folder: Subject.ID?
        let revision: Int
        let generation: Int
    }

    private let store: FolderStore
    private let actions: LibraryActions
    private let onOpenFolder: (Subject) -> Void

    @State private var model = SearchModel()
    @State private var isTyping = false
    @State private var opened: DocumentModel?
    @State private var card: NoteID?
    @State private var error: String?
    @Environment(\.palette) private var palette
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass

    package init(store: FolderStore, actions: LibraryActions, onOpenFolder: @escaping (Subject) -> Void) {
        self.store = store
        self.actions = actions
        self.onOpenFolder = onOpenFolder
    }

    package var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                if let query = model.query { results(query) } else { start }
            }
            .padding(.horizontal, AmgiSpacing.xl)
            .padding(.vertical, AmgiSpacing.lg)
            .frame(maxWidth: 1200, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(palette.background)
        .navigationTitle(model.query == nil ? L("Search") : L("\(model.count(.everything)) found"))
        .searchable(
            text: $model.text, isPresented: $isTyping, placement: .navigationBarDrawer(displayMode: .always),
            prompt: L("Slides, cards and my writing")
        )
        .onSubmit(of: .search) { model.remember() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { folderMenu }
        }
        .onAppear {
            if model.text.isEmpty { isTyping = true }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.read(store) }
        }
        .task(id: Key(text: model.text, folder: model.folder, revision: model.revision, generation: model.generation)) {
            await model.search(deck: model.folder.flatMap { store.settings[$0]?.deckName }, folders: store.active)
        }
        .navigationDestination(item: $card) { CardPage(id: $0).sideMenuButton() }
        .deckPages(actions)
        .covers(with: $opened, onClose: closed, onStudy: actions.study)
        .subjectError($error)
    }

    /// Something may be written now that was not there before.
    private func closed() {
        Task { await model.read(store) }
    }

    private var folderMenu: some View {
        Menu {
            Picker(L("Look In"), selection: $model.folder) {
                Text("All Folders", bundle: .module).tag(Subject.ID?.none)
                ForEach(store.active) { Text($0.name).tag(Optional($0.id)) }
            }
        } label: {
            Label(model.folder ?? L("All Folders"), systemImage: "folder")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityIdentifier("search.folder")
    }

    // MARK: Before the first word

    @ViewBuilder
    private var start: some View {
        if !model.last.isEmpty {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                HStack {
                    heading(L("Last Searches"))
                    Spacer(minLength: 0)
                    Button(L("Clear")) { model.forgetLast() }
                }
                ScrollView(.horizontal) {
                    HStack(spacing: AmgiSpacing.sm) {
                        ForEach(model.last, id: \.self) { words in
                            Button { model.text = words } label: { Text(verbatim: words) }
                                .buttonStyle(.bordered)
                                .buttonBorderShape(.capsule)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        ContentUnavailableView(
            L("Find Anything"), systemImage: "magnifyingglass",
            description: Text("Words on slides, in cards, in your own handwriting, and what was said in the lecture videos.", bundle: .module)
        )
    }

    // MARK: Results

    @ViewBuilder
    private func results(_ query: SearchQuery) -> some View {
        if let reading = model.reading {
            HStack(spacing: AmgiSpacing.sm) {
                ProgressView()
                Text("Reading your slides: \(reading.done) of \(reading.all). There may be more soon.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        if model.count(.everything) == 0 {
            nothing(query)
        } else {
            chips
            ForEach(SearchModel.Part.allCases.filter { $0 != .everything && model.count($0) > 0 }) { part in
                if model.part == .everything || model.part == part { section(part, query) }
            }
        }
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: AmgiSpacing.sm) {
                ForEach(SearchModel.Part.allCases.filter { model.count($0) > 0 }) { part in
                    let isChosen = model.part == part
                    Button { model.part = part } label: {
                        HStack(spacing: AmgiSpacing.sm) {
                            Text(part.label)
                            Text(model.count(part), format: .number).monospacedDigit().opacity(0.7)
                        }
                        .amgiFont(.body)
                        .foregroundStyle(isChosen ? palette.onAccent : palette.textPrimary)
                        .padding(.horizontal, AmgiSpacing.lg)
                        .frame(minHeight: 44)
                        .background(isChosen ? palette.accentFill : palette.surface, in: .capsule)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                    .accessibilityIdentifier("search.part.\(part)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func nothing(_ query: SearchQuery) -> some View {
        ContentUnavailableView {
            Label(L("Nothing with “\(query.text)”"), systemImage: "magnifyingglass")
        } description: {
            if let suggestion = model.found.suggestion {
                Text("Did you mean “\(suggestion)”?", bundle: .module)
            } else if model.folder != nil {
                Text("You looked in one folder only.", bundle: .module)
            }
        } actions: {
            if let suggestion = model.found.suggestion {
                Button(L("Search for “\(suggestion)”")) { model.text = suggestion }
                    .buttonStyle(.amgiProminent)
                    .accessibilityIdentifier("search.suggestion")
            }
            if model.folder != nil { Button(L("Look in All Folders")) { model.folder = nil } }
        }
        .frame(maxWidth: .infinity)
    }

    private func section(_ part: SearchModel.Part, _ query: SearchQuery) -> some View {
        let isAlone = model.part == part, few = part == .slides || part == .exams || part == .own ? (sizeClass == .compact ? 2 : 4) : 3
        let places = isAlone ? model.places(part) : Array(model.places(part).prefix(few))
        return VStack(alignment: .leading, spacing: AmgiSpacing.md) {
            HStack {
                heading(part.label)
                Spacer(minLength: 0)
                if !isAlone, model.count(part) > few {
                    Button(L("All \(model.count(part))")) { model.part = part }
                        .accessibilityIdentifier("search.all.\(part)")
                }
            }
            switch part {
            case .everything: EmptyView()
            case .shelves: shelves(isAlone ? model.shelves : Array(model.shelves.prefix(few)), query)
            case .files:
                rows(places) { FoundFileRow(place: $0) }
            case .slides, .exams:
                tiles { ForEach(places) { place in button(place) { FoundPageTile(place: place, writing: writing(of: place)) } } }
            case .own:
                tiles(least: 280) { ForEach(places) { place in button(place) { FoundOwnTile(place: place, query: query, writing: writing(of: place)) } } }
            case .spoken:
                rows(places) { FoundSpokenRow(place: $0, query: query) }
            case .cards:
                let ids = Array(model.cards.prefix(isAlone ? FoundPlaces.most : few))
                LazyVStack(alignment: .leading, spacing: 0) {
                    CardRows(ids: ids, opened: $card)
                        .padding(.vertical, AmgiSpacing.sm)
                }
                .padding(.horizontal, AmgiSpacing.lg)
                .padding(.vertical, AmgiSpacing.xs)
                .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.card))
            }
            if isAlone, model.count(part) > FoundPlaces.most {
                Text("Only the best \(FoundPlaces.most) are shown. One more word makes it fewer.", bundle: .module)
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    // MARK: Pieces

    private func heading(_ title: String) -> some View {
        Text(title)
            .amgiFont(.sectionHeading)
            .foregroundStyle(palette.textPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private func tiles(least: CGFloat = 200, @ViewBuilder content: () -> some View) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: sizeClass == .compact ? 150 : least), spacing: AmgiSpacing.lg, alignment: .top)],
            alignment: .leading, spacing: AmgiSpacing.lg, content: content
        )
    }

    private func rows(_ places: [FoundPlace], @ViewBuilder row: @escaping (FoundPlace) -> some View) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(places) { place in
                button(place) { line { row(place) } }
                if place.id != places.last?.id { Divider() }
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.card))
    }

    private func shelves(_ some: [FoundShelf], _ query: SearchQuery) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(some) { shelf in
                Group {
                    switch shelf {
                    case .folder(let folder):
                        Button {
                            model.remember()
                            onOpenFolder(folder)
                        } label: {
                            line { FoundShelfRow(shelf: shelf, query: query, tint: store.tint(of:)) }
                        }
                    case .deck(let deck):
                        NavigationLink(value: deck) { line { FoundShelfRow(shelf: shelf, query: query, tint: store.tint(of:)) } }
                            .simultaneousGesture(TapGesture().onEnded { model.remember() })
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.shelf")
                if shelf.id != some.last?.id { Divider() }
            }
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .background(palette.surface, in: .rect(cornerRadius: AmgiRadius.card))
    }

    private func line(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: AmgiSpacing.md) {
            content()
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").foregroundStyle(palette.textTertiary).accessibilityHidden(true)
        }
        .padding(.vertical, AmgiSpacing.sm)
        .frame(minHeight: 52)
        .contentShape(.rect)
    }

    private func button(_ place: FoundPlace, @ViewBuilder label: () -> some View) -> some View {
        Button { open(place) } label: { label() }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.place")
    }

    private func writing(of place: FoundPlace) -> WritingFolder { store.files.writing(on: place.file, of: place.subject) }

    // MARK: Opening

    private func open(_ place: FoundPlace) {
        model.remember()
        perform {
            let document = try store.open(place.file, of: place.subject)
            document.show(place, words: model.query?.text)
            opened = document
        }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }
}

extension DocumentModel {
    /// Goes to a place that was found, and marks the words there.
    func show(_ place: FoundPlace, words: String?) {
        switch place.spot {
        case .start: break
        case .page(let page):
            let hits = words.map(find) ?? []
            if let words, let first = hits.firstIndex(where: { $0.page == page && $0.box == nil }) {
                setFound(FoundWords(words: words, hits: hits, place: first))
            } else {
                show(page: min(page, max(pageCount - 1, 0)))
            }
        case .own(let page, let rect, let box, let derivation, _):
            go(to: page, rect: rect, box: box, derivation: derivation)
            if let words { Task { await markOwn(place, words: words) } }
        case .moment(let video, let time): startsVideo = VideoStart(name: video, time: time)
        }
    }
}

extension DocumentModel {
    /// The handwriting has to be read before the other places are known, so
    /// the bar with "2 of 5" comes a moment after the page.
    func markOwn(_ place: FoundPlace, words: String) async {
        guard case .own(let page, let rect, let box, let derivation, _) = place.spot else { return }
        await readInk()
        let hits = find(words)
        let first = hits.firstIndex { hit in
            guard hit.page == page, hit.box == box, hit.derivation == derivation else { return false }
            guard derivation == nil, let rect, let other = hit.rect else { return true }
            return other.intersects(rect)
        }
        guard found == nil, let first else { return }
        setFound(FoundWords(words: words, hits: hits, place: first), goes: false)
    }
}

/// Where a video begins when the document opens.
struct VideoStart: Equatable {
    let name: String
    let time: Double
}
