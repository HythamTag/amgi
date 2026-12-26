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

/// What the first page of the cards opens.
package enum LibraryPlace: Hashable {
    case allCards, stats
    case deck(DeckID)
}

/// Everything about cards in one place: what there is today, and below it the
/// decks as piles of cards. Each page opens on top of it, so that there is
/// never a second list beside the menu.
package struct LibraryView<AllCards: View, Stats: View>: View {
    private let actions: LibraryActions
    private let allCards: AllCards
    private let stats: Stats
    private let onSwitchProfile: (AmgiAccount) async -> Void
    private let onSync: () -> Void
    private let onImport: () -> Void

    @State private var model = LibraryModel()
    @Binding private var path: NavigationPath
    @State private var isCreating = false
    @State private var renaming: DeckTreeNode?
    @State private var deleting: DeckTreeNode?
    @State private var accounts = AccountStore.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.palette) private var palette

    /// - Parameters:
    ///   - path: what is open, each a `LibraryPlace` or a page of a deck.
    package init(
        path: Binding<NavigationPath>,
        onSwitchProfile: @escaping (AmgiAccount) async -> Void,
        onSync: @escaping () -> Void,
        onImport: @escaping () -> Void,
        actions: LibraryActions,
        @ViewBuilder allCards: () -> AllCards,
        @ViewBuilder stats: () -> Stats
    ) {
        _path = path
        self.allCards = allCards()
        self.stats = stats()
        self.onSwitchProfile = onSwitchProfile
        self.onSync = onSync
        self.onImport = onImport
        self.actions = actions
    }

    package var body: some View {
        NavigationStack(path: $path) {
            shelf
                .navigationDestination(for: LibraryPlace.self) { page($0).sideMenuButton() }
                .deckPages(actions)
        }
        .environment(\.libraryActions, actions)
        .task(id: model.generation) { await model.load() }
        .sheet(isPresented: $isCreating) {
            CreateDeckSheet { isCreating = false }
        }
        .sheet(item: $renaming) { deck in
            RenameDeckSheet(deckId: deck.id, currentName: deck.fullName) { renaming = nil }
        }
        .modifier(DeleteDeckAlerts(model: model, deleting: $deleting))
    }

    // MARK: - Shelf

    private var isPhone: Bool { sizeClass == .compact }

    private var shelf: some View {
        ScrollView {
            if !model.decks.isEmpty {
                VStack(alignment: .leading, spacing: AmgiSpacing.xl) {
                    let due = model.due(exam: actions.exam)
                    CardsHead(cards: model.cards, minutes: model.minutes, first: due.first, hasMore: due.count > 1, onStudy: actions.study)
                    VStack(alignment: .leading, spacing: AmgiSpacing.sm) {
                        ShelfTitle(title: L("Decks"))
                        DeckShelf(size: isPhone ? .phone : .shelf) {
                            ForEach(model.decks) { tile($0) }
                        }
                    }
                }
                .padding(.horizontal, isPhone ? AmgiSpacing.cardInset : AmgiSpacing.xxl)
                .padding(.bottom, AmgiSpacing.xxl)
                .frame(maxWidth: 1160)
                .frame(maxWidth: .infinity)
            }
        }
        .background(palette.background)
        .overlay { listState }
        .refreshable { await model.load() }
        // The number of cards is the title. This one is for the button that
        // goes back.
        .navigationTitle(L("Cards"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .toolbar { toolbarContent }
        .sideMenuButton()
    }

    private func tile(_ deck: DeckTreeNode) -> some View {
        DeckTile(deck: deck, tint: actions.cover(of: deck.asDeckInfo), size: isPhone ? .phone : .shelf, place: LibraryPlace.deck(deck.id)) {
            Section {
                Button(L("Study"), systemImage: "play") { actions.study(deck.id) }
                    .disabled(deck.counts.total == 0)
                Button(L("Show Cards"), systemImage: "list.bullet.rectangle") { actions.showCards(deck.asDeckInfo) }
            }
            Section {
                Button(L("Rename…"), systemImage: "pencil") { renaming = deck }
                Button(L("Delete…"), systemImage: "trash", role: .destructive) { deleting = deck }
            }
        }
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
        if !model.decks.isEmpty {
            ToolbarItem(placement: .topBarTrailing) { opener(.allCards, L("All Cards"), "magnifyingglass", id: "library.all") }
            ToolbarItem(placement: .topBarTrailing) { opener(.stats, L("Stats"), "chart.bar", id: "library.stats") }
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

    private func opener(_ place: LibraryPlace, _ title: String, _ symbol: String, id: String) -> some View {
        Button { path.append(place) } label: {
            if isPhone {
                Label(title, systemImage: symbol)
            } else {
                // The bar would show only the symbol of a label.
                HStack(spacing: AmgiSpacing.xs) {
                    Image(systemName: symbol).accessibilityHidden(true)
                    Text(title)
                }
            }
        }
        .accessibilityIdentifier(id)
    }

    // MARK: - Pages

    @ViewBuilder
    private func page(_ place: LibraryPlace) -> some View {
        switch place {
        case .allCards: allCards
        case .stats: stats
        case .deck(let id):
            if let deck = model.deck(id) {
                DeckDetailView(deck: deck.asDeckInfo).id(deck.fullName)
            } else if model.phase == .loaded {
                // Another device can delete it at any time.
                ContentUnavailableView(L("This Deck Is Gone"), systemImage: "rectangle.stack")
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
                        : L("The deck, the decks inside it and all their cards are deleted.")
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
