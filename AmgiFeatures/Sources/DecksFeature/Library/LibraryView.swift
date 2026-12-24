//
//  LibraryView.swift
//  DecksFeature
//

package import SwiftUI
package import AnkiKit
package import AppCore
import AppShared
import Sharing
import Theme
import UI

/// What the library's list can select.
enum LibraryItem: Hashable {
    case today
    case deck(DeckID)
}

/// The decks as an outline, with the selected deck beside it. On iPhone the
/// deck opens on top of the list.
package struct LibraryView: View {
    private let actions: LibraryActions
    private let onSwitchProfile: (AmgiAccount) async -> Void
    private let onSync: () -> Void
    private let onImport: () -> Void

    @State private var model = LibraryModel()
    @State private var selection: LibraryItem?
    @State private var searchText = ""
    @State private var isCreating = false
    @State private var renaming: DeckTreeNode?
    @State private var deleting: DeckTreeNode?
    @State private var accounts = AccountStore.shared
    @SceneStorage("library.expandedDecks") private var expandedDecks = ""
    @Shared(.appStorage(AppearancePreferences.Keys.showProfileInToolbar))
    private var showProfileInToolbar = true
    @Environment(\.horizontalSizeClass) private var sizeClass

    package init(
        onSwitchProfile: @escaping (AmgiAccount) async -> Void,
        onSync: @escaping () -> Void,
        onImport: @escaping () -> Void,
        onStudy: @escaping (DeckID) -> Void,
        onShowCards: @escaping (DeckInfo) -> Void
    ) {
        self.onSwitchProfile = onSwitchProfile
        self.onSync = onSync
        self.onImport = onImport
        actions = LibraryActions(study: onStudy, showCards: onShowCards)
    }

    package var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail.navigationDestination(for: DeckInfo.self) { DeckDetailView(deck: $0) }
            }
                // A new selection starts at its own page, not inside the
                // subdeck that was open before.
                .id(selection)
        }
        .navigationSplitViewStyle(.balanced)
        .environment(\.libraryActions, actions)
        .task(id: model.generation) { await model.load() }
        .onAppear {
            // Beside the list there is always a page; on its own the list
            // comes first.
            if sizeClass == .regular, selection == nil { selection = .today }
        }
        .sheet(isPresented: $isCreating) {
            CreateDeckSheet { isCreating = false }
        }
        .sheet(item: $renaming) { deck in
            RenameDeckSheet(deckId: deck.id, currentName: deck.fullName) { renaming = nil }
        }
        .modifier(DeleteDeckAlerts(model: model, deleting: $deleting))
    }

    // MARK: - List

    private var sidebar: some View {
        List(selection: $selection) {
            if searchText.isEmpty {
                NavigationLink(value: LibraryItem.today) {
                    Label(L("Today"), systemImage: "calendar")
                }
                .badge(model.due.total)
                Section(L("Decks")) {
                    ForEach(model.decks) { deck in
                        DeckOutline(deck: deck, expanded: expanded, rename: { renaming = $0 }, delete: { deleting = $0 })
                    }
                }
            } else {
                ForEach(model.matches(searchText)) { deck in
                    DeckLink(deck: deck, showsPath: true, rename: { renaming = $0 }, delete: { deleting = $0 })
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if !searchText.isEmpty, model.matches(searchText).isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .refreshable { await model.load() }
        .searchable(text: $searchText, prompt: L("Search decks"))
        .navigationTitle(L("Library"))
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
        .toolbar { toolbarContent }
    }

    private var expanded: Binding<Set<DeckID>> {
        Binding(
            get: { Set(expandedDecks.split(separator: ",").compactMap { Int64($0) }.map { DeckID($0) }) },
            set: { expandedDecks = $0.map(\.rawValue).sorted().map(String.init).joined(separator: ",") }
        )
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if showProfileInToolbar, accounts.accounts.count > 1 {
            ToolbarItem(placement: .topBarLeading) {
                ProfilePickerMenu(onSwitch: onSwitchProfile)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(L("Sync"), systemImage: "arrow.triangle.2.circlepath", action: onSync)
                .keyboardShortcut("r", modifiers: .command)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button(L("New Deck…"), systemImage: "plus.rectangle.on.rectangle") { isCreating = true }
                Button(L("Import Deck…"), systemImage: "square.and.arrow.down", action: onImport)
            } label: {
                Label(L("Add"), systemImage: "plus")
            }
        }
    }

    // MARK: - Page

    @ViewBuilder
    private var detail: some View {
        if case .deck(let id) = selection, let deck = model.deck(id) {
            DeckDetailView(deck: deck.asDeckInfo)
                .id(deck.fullName)
        } else {
            TodayView(
                model: model,
                onOpen: { selection = .deck($0) },
                onCreate: { isCreating = true },
                onImport: onImport
            )
        }
    }
}

/// What a deck row or page can ask the app to do.
struct LibraryActions {
    var study: (DeckID) -> Void = { _ in }
    var showCards: (DeckInfo) -> Void = { _ in }
}

extension EnvironmentValues {
    @Entry var libraryActions = LibraryActions()
}

// MARK: - Rows

private extension Set {
    subscript(contains element: Element) -> Bool {
        get { contains(element) }
        set { if newValue { insert(element) } else { remove(element) } }
    }
}

/// A deck and, when open, its subdecks.
private struct DeckOutline: View {
    let deck: DeckTreeNode
    @Binding var expanded: Set<DeckID>
    let rename: (DeckTreeNode) -> Void
    let delete: (DeckTreeNode) -> Void

    var body: some View {
        if deck.children.isEmpty {
            DeckLink(deck: deck, rename: rename, delete: delete)
        } else {
            DisclosureGroup(isExpanded: $expanded[contains: deck.id]) {
                ForEach(deck.children) { child in
                    DeckOutline(deck: child, expanded: $expanded, rename: rename, delete: delete)
                }
            } label: {
                DeckLink(deck: deck, rename: rename, delete: delete)
            }
        }
    }
}

private struct DeckLink: View {
    @Environment(\.palette) private var palette
    @Environment(\.libraryActions) private var actions
    let deck: DeckTreeNode
    var showsPath = false
    let rename: (DeckTreeNode) -> Void
    let delete: (DeckTreeNode) -> Void

    var body: some View {
        NavigationLink(value: LibraryItem.deck(deck.id)) {
            Label {
                VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                    Text(deck.name).lineLimit(2)
                    if showsPath, let path {
                        Text(path)
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
            } icon: {
                Image(systemName: deck.isFiltered ? "line.3.horizontal.decrease.circle" : "rectangle.stack")
            }
        }
        .badge(deck.counts.total)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(L("Delete"), systemImage: "trash", role: .destructive) { delete(deck) }
            Button(L("Rename"), systemImage: "pencil") { rename(deck) }
        }
        .contextMenu {
            Section {
                Button(L("Study"), systemImage: "play") { actions.study(deck.id) }
                    .disabled(deck.counts.total == 0)
                Button(L("Show Cards"), systemImage: "list.bullet.rectangle") { actions.showCards(deck.asDeckInfo) }
            }
            Section {
                Button(L("Rename…"), systemImage: "pencil") { rename(deck) }
                Button(L("Delete…"), systemImage: "trash", role: .destructive) { delete(deck) }
            }
        }
    }

    private var path: String? {
        let parents = deck.fullName.components(separatedBy: "::").dropLast()
        return parents.isEmpty ? nil : parents.joined(separator: " › ")
    }
}

// MARK: - Delete

private struct DeleteDeckAlerts: ViewModifier {
    let model: LibraryModel
    @Binding var deleting: DeckTreeNode?

    func body(content: Content) -> some View {
        content
            .alert(
                L("Delete “\(deleting?.name ?? "")”?"),
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { deck in
                Button(L("Delete"), role: .destructive) { Task { await model.delete(deck.id) } }
                Button(L("Cancel"), role: .cancel) {}
            } message: { deck in
                Text(
                    deck.children.isEmpty
                        ? L("The deck and all its cards are deleted.")
                        : L("The deck, its subdecks and all their cards are deleted.")
                )
            }
            .alert(
                L("Couldn't Delete the Deck"),
                isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
                presenting: model.errorMessage
            ) { _ in
                Button(L("OK"), role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }
}
