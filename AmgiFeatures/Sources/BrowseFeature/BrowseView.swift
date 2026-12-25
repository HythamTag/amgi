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

/// Every card in the collection: the list on the left, the selected card on
/// the right. As a table the list has the whole width, and the card opens on
/// top of it, as on iPhone.
package struct BrowseView: View {
    @State private var model: BrowseModel
    @State private var selection: Set<NoteID> = []
    @State private var editMode: EditMode = .inactive
    @State private var destination: BrowseDestination?
    @FocusState private var searchFocused: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("browse.showsTable") private var prefersTable = false
    @Binding private var deckRequest: DeckInfo?
    private let onStudy: (DeckID) -> Void

    /// - Parameters:
    ///   - deckRequest: a deck another screen asked to show. The view applies
    ///     it as the deck filter and clears it.
    ///   - onStudy: starts studying a deck.
    package init(deckRequest: Binding<DeckInfo?> = .constant(nil), onStudy: @escaping (DeckID) -> Void = { _ in }) {
        _model = State(initialValue: BrowseModel())
        _deckRequest = deckRequest
        self.onStudy = onStudy
    }

    /// Seeded init for previews and tests.
    init(model: BrowseModel) {
        _model = State(initialValue: model)
        _deckRequest = .constant(nil)
        onStudy = { _ in }
    }

    // The body is split into layers: one chained expression blows past the
    // Swift type-checker's time budget.
    package var body: some View {
        columns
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

    /// A table needs room for its columns.
    private var canShowTable: Bool { sizeClass == .regular && !typeSize.isAccessibilitySize }
    private var isTable: Bool { canShowTable && prefersTable }

    @ViewBuilder
    private var columns: some View {
        if isTable {
            NavigationStack {
                listColumn.navigationDestination(item: openedCard) { id in
                    CardDetail(model: model, id: id) { destination = $0 }
                }
            }
        } else {
            NavigationSplitView {
                listColumn
            } detail: {
                NavigationStack { detailColumn }
            }
            .navigationSplitViewStyle(.balanced)
        }
    }

    /// In the table a tap opens the card; going back lets it go.
    private var openedCard: Binding<NoteID?> {
        Binding {
            !isSelecting && selection.count == 1 ? selection.first : nil
        } set: {
            if $0 == nil { selection = [] }
        }
    }

    // MARK: - List

    private var isSelecting: Bool { editMode.isEditing }

    private var listColumn: some View {
        BrowseList(model: model, isTable: isTable, selection: $selection) { destination = $0 }
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    BrowseFilterChips(model: model)
                    if isTable, !model.noteIDs.isEmpty { CardTableHeader(model: model) }
                }
            }
            .environment(\.editMode, $editMode)
            .searchable(text: $model.searchText, prompt: L("Search all cards"))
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
                NoteSelectionBar(model: model, ids: selection, isWide: isTable, onStudy: study) { destination = $0 }
            }
        } else {
            if canShowTable {
                ToolbarItem(placement: .topBarTrailing) {
                    Toggle(L("Show as Table"), systemImage: "tablecells", isOn: $prefersTable)
                        .accessibilityIdentifier("browse.table")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                BrowseFilterButton(model: model)
            }
            ToolbarItem(placement: .topBarTrailing) { addMenu }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
    }

    private func study() {
        Task {
            guard let deck = await model.study(selection) else { return }
            editMode = .inactive
            onStudy(deck)
        }
    }

    private var addMenu: some View {
        Menu {
            Button(L("New Card…"), systemImage: "square.and.pencil") { destination = .addNote }
                .keyboardShortcut("n", modifiers: .command)
            Button(L("Hide Parts of a Picture…"), systemImage: "rectangle.on.rectangle") {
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
                Button(L("Check One by One…"), systemImage: "checklist") { destination = .check(model.shownIDs) }
                    .disabled(model.noteIDs.isEmpty)
                    .accessibilityIdentifier("browse.check")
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
            CardDetail(model: model, id: id) { destination = $0 }
                .id(id)
        } else if selection.isEmpty {
            ContentUnavailableView(
                L("No Card Selected"),
                systemImage: "note.text",
                description: Text("Choose a card from the list to read or change it.", bundle: .module)
            )
        } else {
            ContentUnavailableView(L("\(selection.count) Cards Selected"), systemImage: "square.stack")
        }
    }
}

extension NoteSortOrder {
    var title: String {
        switch self {
        case .created: L("As Added")
        case .modified: L("Last Changed")
        case .sortField: L("Question, A to Z")
        case .due: L("Comes Back First")
        case .interval: L("Shortest Break")
        case .lapses: L("Missed Most")
        case .notetype: L("Card Type")
        }
    }

    var isDownward: Bool { self == .modified || self == .lapses }
}

// MARK: - BrowseList

/// The note list with its empty states. Owns no I/O, so it renders in a
/// preview from a seeded model.
struct BrowseList: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette
    let model: BrowseModel
    var isTable = false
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

    private var columns: [CardColumn]? { isTable ? CardColumn.shown(isGrouped: model.isGrouped) : nil }

    private func rows(_ ids: [NoteID]) -> some View {
        ForEach(ids, id: \.self) { id in
            BrowseNoteRow(model: model, id: id, columns: columns)
                .listRowInsets(isTable ? EdgeInsets(top: 0, leading: AmgiSpacing.xl, bottom: 0, trailing: AmgiSpacing.xl) : nil)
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
                    Label(L("No Matching Cards"), systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text(model.filterSummary ?? "")
                } actions: {
                    Button(L("Clear Filters")) { model.clearFilters() }
                }
            } else if model.searchText.isEmpty {
                ContentUnavailableView {
                    Label(L("No Cards Yet"), systemImage: "note.text")
                } description: {
                    Text("Cards you add or import appear here.", bundle: .module)
                } actions: {
                    Button(L("New Card…")) { present(.addNote) }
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
struct BrowseNoteRow: View {
    @Environment(\.palette) private var palette
    let model: BrowseModel
    let id: NoteID
    /// Set in the table.
    var columns: [CardColumn]?
    @State private var loaded: NoteSummary?
    @State private var status: CardStatus?

    var body: some View {
        let summary = loaded ?? model.cachedSummary(for: id)
        Group {
            if let columns { line(columns, summary) } else { item(summary) }
        }
        .redacted(reason: summary == nil ? .placeholder : [])
        .accessibilityElement(children: .combine)
        .task(id: model.revision) {
            if let fresh = await model.summary(for: id) { loaded = fresh }
            if let fresh = await model.status(of: id) { status = fresh }
        }
    }

    private var isPaused: Bool { model.suspended.contains(id) }

    private func title(_ summary: NoteSummary?) -> some View {
        Text(summary?.title ?? L("Loading…"))
            .amgiFont(.body)
            .foregroundStyle(palette.textPrimary)
    }

    private func item(_ summary: NoteSummary?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AmgiSpacing.sm) {
            CardStatusSign(status: status, isPaused: isPaused)
            VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                title(summary).lineLimit(2)
                Text(status?.text(isPaused: isPaused) ?? " ")
                    .amgiFont(.caption)
                    .foregroundStyle(status?.level == .missed && !isPaused ? palette.danger : palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            marks(isMarked: summary?.isMarked == true)
        }
    }

    private func line(_ columns: [CardColumn], _ summary: NoteSummary?) -> some View {
        CardTableLine(columns: columns) { column in
            if column == .question {
                HStack(spacing: AmgiSpacing.sm) {
                    CardStatusSign(status: status, isPaused: isPaused)
                    title(summary)
                    marks(isMarked: summary?.isMarked == true)
                }
            } else {
                let text = status.map { column.text($0, isPaused: isPaused) } ?? ""
                Text(text)
                    .amgiFont(.body, .monospacedDigits)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityLabel(text.isEmpty ? "" : "\(column.title): \(text)")
            }
        }
        .frame(minHeight: 44)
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

// MARK: - Preview

#if DEBUG
#Preview {
    BrowseView()
}
#endif
