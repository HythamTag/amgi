//
//  BrowseView.swift
//  BrowseFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

package import SwiftUI
import AppCore
import AppShared
import AnkiClients
package import AnkiKit
import Theme
import SwiftUINavigation

/// Every note in the collection: the list on the left, the selected note on
/// the right. On iPhone the note opens on top of the list.
package struct BrowseView: View {
    @State private var model: BrowseModel
    @State private var selection: Set<NoteID> = []
    @State private var editMode: EditMode = .inactive
    @State private var destination: BrowseDestination?
    @FocusState private var searchFocused: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding private var deckRequest: DeckInfo?

    /// - Parameter deckRequest: a deck another screen asked to show. The view
    ///   applies it as the deck filter and clears it.
    package init(deckRequest: Binding<DeckInfo?> = .constant(nil)) {
        _model = State(initialValue: BrowseModel())
        _deckRequest = deckRequest
    }

    /// Seeded init for previews and tests.
    init(model: BrowseModel) {
        _model = State(initialValue: model)
        _deckRequest = .constant(nil)
    }

    // The body is split into layers: one chained expression blows past the
    // Swift type-checker's time budget.
    package var body: some View {
        NavigationSplitView {
            listColumn
        } detail: {
            NavigationStack { detailColumn }
        }
        .navigationSplitViewStyle(.balanced)
        .modifier(BrowsePresentations(model: model, destination: $destination))
        .onChange(of: deckRequest, initial: true) { _, deck in
            guard let deck else { return }
            model.activeDeck = deck
            model.activeTag = nil
            model.activeState = nil
            model.searchText = ""
            deckRequest = nil
        }
        .task(id: model.generation) { await model.loadContext() }
        // Keyed on everything the list depends on: SwiftUI cancels the
        // previous run, which is what debounces typing and keeps a stale
        // result from landing.
        .task(id: model.searchKey) { await model.performSearch() }
        .task(id: model.groupKey) { await model.loadGroups() }
    }

    // MARK: - List

    private var isSelecting: Bool { editMode.isEditing }

    private var listColumn: some View {
        BrowseList(model: model, selection: $selection) { destination = $0 }
            .safeAreaInset(edge: .top, spacing: 0) { BrowseFilterChips(model: model) }
            .environment(\.editMode, $editMode)
            .searchable(text: $model.searchText, prompt: L("Search notes..."))
            .searchFocused($searchFocused)
            .navigationTitle(isSelecting ? L("\(selection.count) Selected") : L("All Cards"))
            .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 460)
            .toolbar { listToolbar }
            .onChange(of: isSelecting) { if !isSelecting { selection = [] } }
            // The selection's actions take the tab bar's place, as in Files.
            .toolbarVisibility(isSelecting && sizeClass == .compact ? .hidden : .automatic, for: .tabBar)
            .onChange(of: model.revision) { selection.formIntersection(model.noteIDs) }
    }

    @ToolbarContentBuilder
    private var listToolbar: some ToolbarContent {
        if isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                let allSelected = selection.count == model.noteIDs.count
                Button(allSelected ? L("Deselect All") : L("Select All")) {
                    selection = allSelected ? [] : Set(model.noteIDs)
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L("Done")) { editMode = .inactive }
            }
            ToolbarItemGroup(placement: .bottomBar) {
                NoteSelectionBar(model: model, ids: selection) { destination = $0 }
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                BrowseFilterButton(model: model)
            }
            ToolbarItem(placement: .topBarTrailing) { addMenu }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
    }

    private var addMenu: some View {
        Menu {
            Button(L("Add Note…"), systemImage: "square.and.pencil") { destination = .addNote }
                .keyboardShortcut("n", modifiers: .command)
            Button(L("Add Image Occlusion…"), systemImage: "rectangle.on.rectangle") {
                destination = .addImageOcclusion
            }
        } label: {
            Label(L("Add"), systemImage: "plus")
        }
    }

    private var moreMenu: some View {
        Menu {
            Section {
                Button(L("Select"), systemImage: "checkmark.circle") { editMode = .active }
                    .disabled(model.noteIDs.isEmpty)
                Button(L("Undo"), systemImage: "arrow.uturn.backward") {
                    Task { await model.undo() }
                }
                .disabled(!model.canUndo)
            }
            Section {
                Toggle(L("Group by Deck"), systemImage: "rectangle.stack", isOn: $model.isGrouped)
                Picker(L("Sort By"), selection: $model.sortOrder) {
                    ForEach(NoteSortOrder.allCases, id: \.self) { order in
                        Text(order.title).tag(order)
                    }
                }
                .pickerStyle(.menu)
            }
            Section {
                Button(L("Find"), systemImage: "magnifyingglass") { searchFocused = true }
                    .keyboardShortcut("f", modifiers: .command)
                Button(L("Tags…"), systemImage: "tag") { destination = .allTags }
                Button(L("Find Duplicates"), systemImage: "doc.on.doc") { destination = .duplicates }
                Button(L("Find & Replace…"), systemImage: "text.magnifyingglass") {
                    destination = .findReplace([])
                }
            }
        } label: {
            Label(L("More"), systemImage: "ellipsis")
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detailColumn: some View {
        if !isSelecting, selection.count == 1, let id = selection.first {
            BrowseNoteDetail(model: model, id: id) { destination = $0 }
                .id(id)
        } else if selection.isEmpty {
            ContentUnavailableView(
                L("No Note Selected"),
                systemImage: "note.text",
                description: Text("Choose a note from the list to read or edit it.", bundle: .module)
            )
        } else {
            ContentUnavailableView(L("\(selection.count) Notes Selected"), systemImage: "square.stack")
        }
    }
}

extension NoteSortOrder {
    var title: String {
        switch self {
        case .modified: L("Last Edited")
        case .created: L("Date Added")
        case .sortField: L("Title (A→Z)")
        case .notetype: L("Type (A→Z)")
        }
    }
}

// MARK: - BrowseList

/// The note list with its empty states. Owns no I/O, so it renders in a
/// preview from a seeded model.
struct BrowseList: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette
    let model: BrowseModel
    @Binding var selection: Set<NoteID>
    let present: (BrowseDestination) -> Void

    var body: some View {
        List(selection: $selection) {
            if model.noteIDs.isEmpty || (model.isGrouped && model.awaitsGroups) {
                EmptyView()
            } else if model.isGrouped, !model.groups.isEmpty {
                ForEach(model.groups) { group in
                    let isOpen = model.isOpen(group)
                    Section {
                        if isOpen { rows(group.noteIDs) }
                    } header: {
                        NoteGroupHeader(group: group, root: model.activeDeck, isOpen: isOpen) { model.toggle(group) }
                    }
                }
            } else {
                rows(model.noteIDs)
            }
        }
        .animation(AmgiMotion.standard, value: model.groups.map(model.isOpen))
        .listStyle(.plain)
        .contextMenu(forSelectionType: NoteID.self) { ids in
            NoteActionButtons(model: model, ids: ids, present: present)
        }
        .overlay { emptyState }
    }

    private func rows(_ ids: [NoteID]) -> some View {
        ForEach(ids, id: \.self) { id in
            BrowseNoteRow(model: model, id: id)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(L("Delete"), systemImage: "trash", role: .destructive) { present(.delete([id])) }
                    flagButton(id)
                }
        }
    }

    /// Mail's shape: one swipe sets the flag, another takes it off.
    private func flagButton(_ id: NoteID) -> some View {
        let isFlagged = model.flags[id] != nil
        return Button(isFlagged ? L("Clear flag") : L("Flag"), systemImage: isFlagged ? "flag.slash" : "flag") {
            Task { await model.perform(.cards(.flag(isFlagged ? 0 : 1)), on: [id]) }
        }
        .tint(palette.warning)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.noteIDs.isEmpty {
            if model.isLoading || model.revision == 0 {
                ProgressView()
            } else if model.searchFailed {
                ContentUnavailableView {
                    Label(L("Search Failed"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text("The collection couldn't be searched.", bundle: .module)
                } actions: {
                    Button(L("Try Again")) { Task { await model.performSearch(debounce: .zero) } }
                }
            } else if model.isFiltered {
                ContentUnavailableView {
                    Label(L("No Matching Notes"), systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text(model.filterSummary ?? "")
                } actions: {
                    Button(L("Clear Filters")) { model.clearFilters() }
                }
            } else if model.searchText.isEmpty {
                ContentUnavailableView {
                    Label(L("No Notes Yet"), systemImage: "note.text")
                } description: {
                    Text("Notes you add or import appear here.", bundle: .module)
                } actions: {
                    Button(L("Add Note…")) { present(.addNote) }
                }
            } else {
                ContentUnavailableView.search(text: model.searchText)
            }
        } else if model.isGrouped, model.awaitsGroups {
            ProgressView()
        }
    }
}

// MARK: - BrowseNoteRow

/// Loads its note when it appears, so a list of any length opens at once.
private struct BrowseNoteRow: View {
    @Environment(\.palette) private var palette
    let model: BrowseModel
    let id: NoteID
    @State private var loaded: NoteSummary?
    @State private var status: CardStatus?

    var body: some View {
        let summary = loaded ?? model.cachedSummary(for: id)
        let isPaused = model.suspended.contains(id)
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
            CardStatusSign(status: status, isPaused: isPaused)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                Text(summary?.title ?? L("Loading…"))
                    .amgiFont(.body)
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(2)
                Text(status?.text(isPaused: isPaused) ?? " ")
                    .amgiFont(.caption)
                    .foregroundStyle(status?.level == .missed && !isPaused ? palette.danger : palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            marks(isMarked: summary?.isMarked == true)
        }
        .redacted(reason: summary == nil ? .placeholder : [])
        .accessibilityElement(children: .combine)
        .task(id: model.revision) {
            if let fresh = await model.summary(for: id) { loaded = fresh }
            if let fresh = await model.status(of: id) { status = fresh }
        }
    }

    private func marks(isMarked: Bool) -> some View {
        HStack(spacing: AmgiSpacing.xs) {
            if isMarked {
                Image(systemName: "star.fill")
                    .foregroundStyle(palette.accent)
                    .accessibilityLabel(L("Marked"))
            }
            if let flag = model.flags[id] {
                Image(systemName: CardFlag.symbol(flag))
                    .foregroundStyle(CardFlag.color(flag))
                    .accessibilityLabel(CardFlag.name(flag))
            }
        }
        .amgiFont(.caption)
    }
}

// MARK: - BrowseNoteDetail

private struct BrowseNoteDetail: View {
    let model: BrowseModel
    let id: NoteID
    let present: (BrowseDestination) -> Void

    @State private var note: NoteRecord?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let note {
                NoteEditingDestinationView(note: note) {}
            } else if isMissing {
                ContentUnavailableView(L("Note unavailable"), systemImage: "questionmark.folder")
            } else {
                ProgressView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    NoteActionButtons(model: model, ids: [id], present: present)
                } label: {
                    Label(L("Note actions"), systemImage: "ellipsis")
                }
            }
        }
        .task(id: model.revision) {
            let fresh = await model.note(id)
            if let fresh { note = fresh }
            isMissing = fresh == nil && note == nil
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    BrowseView()
}
#endif
