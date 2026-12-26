//
//  LibraryView.swift
//  DecksFeature
//

package import SwiftUI
package import AnkiKit
package import AppCore
import AppShared
import Theme
import UI

/// What the list of decks can open.
package enum LibraryPlace: Hashable {
    case allCards, stats
    case deck(DeckID)
}

/// Everything about cards in one place: all of them, the numbers, and below
/// the decks as an outline. What is selected stands beside the list; on iPhone it opens on
/// top of it.
package struct LibraryView<AllCards: View, Stats: View>: View {
    private let actions: LibraryActions
    private let allCards: AllCards
    private let stats: Stats
    private let onSwitchProfile: (AmgiAccount) async -> Void
    private let onSync: () -> Void
    private let onImport: () -> Void

    @State private var model = LibraryModel()
    @Binding private var selection: LibraryPlace?
    @State private var isCreating = false
    @State private var renaming: DeckTreeNode?
    @State private var deleting: DeckTreeNode?
    @State private var accounts = AccountStore.shared
    @SceneStorage("library.expandedDecks") private var expandedDecks = ""
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// - Parameters:
    ///   - allCards: the page with every card. It has its own navigation.
    ///   - stats: the page with the numbers. It has its own navigation too.
    package init(
        selection: Binding<LibraryPlace?>,
        onSwitchProfile: @escaping (AmgiAccount) async -> Void,
        onSync: @escaping () -> Void,
        onImport: @escaping () -> Void,
        actions: LibraryActions,
        @ViewBuilder allCards: () -> AllCards,
        @ViewBuilder stats: () -> Stats
    ) {
        _selection = selection
        self.allCards = allCards()
        self.stats = stats()
        self.onSwitchProfile = onSwitchProfile
        self.onSync = onSync
        self.onImport = onImport
        self.actions = actions
    }

    package var body: some View {
        // The list always stands beside the deck; the only button for a side
        // is the one of the menu.
        NavigationSplitView(columnVisibility: .constant(.all)) {
            sidebar
        } detail: {
            // The list beside it has the button for the menu.
            detail.environment(\.sideMenu, nil)
        }
        .navigationSplitViewStyle(.balanced)
        .environment(\.libraryActions, actions)
        .task(id: model.generation) {
            await model.load()
            // Beside the list there is always something; on its own the list
            // comes first.
            if sizeClass == .regular, model.phase == .loaded, chosenDeck == nil, selection != .allCards, selection != .stats {
                selection = model.decks.first.map { .deck($0.id) }
            }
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
            if !model.decks.isEmpty {
                NavigationLink(value: LibraryPlace.allCards) {
                    Label(L("All Cards"), systemImage: "rectangle.and.text.magnifyingglass")
                }
                .listRowBackground(ChosenRow(isChosen: selection == .allCards))
                .accessibilityIdentifier("library.all")
                NavigationLink(value: LibraryPlace.stats) {
                    Label(L("Stats"), systemImage: "chart.bar")
                }
                .listRowBackground(ChosenRow(isChosen: selection == .stats))
                .accessibilityIdentifier("library.stats")
            }
            Section(L("Decks")) {
                ForEach(model.decks) { deck in
                    DeckOutline(deck: deck, selection: selection, expanded: expanded, rename: { renaming = $0 }, delete: { deleting = $0 })
                }
            }
        }
        .listStyle(.sidebar)
        .overlay { listState }
        .refreshable { await model.load() }
        .navigationTitle(L("Cards"))
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 420)
        .toolbar(removing: .sidebarToggle)
        .toolbar { toolbarContent }
        .sideMenuButton()
    }

    /// Why the list is empty, and what to do about it.
    @ViewBuilder
    private var listState: some View {
        switch model.phase {
        case .loading:
            ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label(L("Couldn't Load Your Decks"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button(L("Try Again")) { Task { await model.load() } }
            }
        case .loaded where model.decks.isEmpty:
            ContentUnavailableView {
                Label(L("No Decks Yet"), systemImage: "rectangle.stack")
            } description: {
                Text("Import a deck file, or make your own deck and add cards to it.", bundle: .module)
            } actions: {
                Button(L("Import Deck…"), action: onImport).buttonStyle(.amgiProminent)
                Button(L("New Deck…")) { isCreating = true }
            }
        case .loaded:
            EmptyView()
        }
    }

    private var expanded: Binding<Set<DeckID>> {
        Binding(
            get: { Set(expandedDecks.split(separator: ",").compactMap { Int64($0) }.map { DeckID($0) }) },
            set: { expandedDecks = $0.map(\.rawValue).sorted().map(String.init).joined(separator: ",") }
        )
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if accounts.accounts.count > 1 {
            ToolbarItem(placement: .topBarLeading) {
                ProfilePickerMenu(onSwitch: onSwitchProfile)
            }
        }
        // On iPad the menu at the side has it.
        if sizeClass == .compact {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Sync"), systemImage: "arrow.triangle.2.circlepath", action: onSync)
            }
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

    private var chosenDeck: DeckTreeNode? {
        if case .deck(let id) = selection { model.deck(id) } else { nil }
    }

    @ViewBuilder
    private var detail: some View {
        if selection == .allCards {
            allCards
        } else if selection == .stats {
            stats
        } else {
            NavigationStack {
                Group {
                    if let deck = chosenDeck {
                        DeckDetailView(deck: deck.asDeckInfo).id(deck.fullName)
                    } else if model.phase == .loaded, !model.decks.isEmpty {
                        ContentUnavailableView(L("Choose a Deck"), systemImage: "rectangle.stack")
                    }
                }
                .deckPages(actions)
            }
            // A new selection starts at its own page, not inside the subdeck
            // that was open before.
            .id(selection)
        }
    }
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
    let selection: LibraryPlace?
    @Binding var expanded: Set<DeckID>
    let rename: (DeckTreeNode) -> Void
    let delete: (DeckTreeNode) -> Void

    var body: some View {
        if deck.children.isEmpty {
            link
        } else {
            DisclosureGroup(isExpanded: $expanded[contains: deck.id]) {
                ForEach(deck.children) { child in
                    DeckOutline(deck: child, selection: selection, expanded: $expanded, rename: rename, delete: delete)
                }
            } label: {
                link
            }
        }
    }

    private var link: some View {
        DeckLink(deck: deck, rename: rename, delete: delete)
            .listRowBackground(ChosenRow(isChosen: selection == .deck(deck.id)))
    }
}

/// The same look as in the menu at the side. The system's own leaves out a row
/// that was chosen before the list was there.
private struct ChosenRow: View {
    let isChosen: Bool
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        RoundedRectangle(cornerRadius: AmgiRadius.control)
            .fill(isChosen && sizeClass != .compact ? palette.accentSoft : .clear)
    }
}

private struct DeckLink: View {
    @Environment(\.libraryActions) private var actions
    let deck: DeckTreeNode
    let rename: (DeckTreeNode) -> Void
    let delete: (DeckTreeNode) -> Void

    var body: some View {
        NavigationLink(value: LibraryPlace.deck(deck.id)) {
            Label {
                Text(deck.name).lineLimit(2)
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
