//
//  RootView.swift
//  RootFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

public import SwiftUI
import AppCore
import AppShared
import Handwriting
import Theme
import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import ReaderFeature
import ReviewFeature
import Sharing
import SyncFeature
import SettingsFeature
import SubjectsFeature

/// The app's whole view composition. The host target supplies only `@main`.
///
/// Owns the routing between onboarding, the tab bar, and the startup-error
/// screen; the cross-cutting flows above the tabs (sync, deck import, the
/// review cover); and the root chrome (`.themedRoot()`, the app font, the
/// profile re-id, the deep link, the scene-phase widget refresh).
public struct RootView: View {
    public init() {}

    @Shared(.onboardingCompleted) private var onboardingCompleted
    @Environment(\.scenePhase) private var scenePhase
    @Shared(.appStorage(AppearancePreferences.Keys.appFont))
    private var appFontRaw: String = AppFont.system.rawValue

    @Dependency(\.collectionStore) private var store
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.studyRounds) private var rounds
    @Dependency(\.context) private var context
    @Bindable private var accountStore = AccountStore.shared

    @State private var pendingReviewDeckId: DeckID?
    /// Still slides off the screen.
    @State private var closingRound: DeckID?
    @State private var showImport = false
    @State private var openedFile: URL?
    @State private var refreshID = UUID()
    @State private var wordSheet: WordSpotlightSheet?
    private let wordSpotlight = WordSpotlightController.shared
    @State private var formulas = KnownFormulaLoader()
    private let computerLinks = ComputerLinkInbox.shared
    @State private var lastLoad = Date()

    @Shared(.appStorage(ReaderPreferences.Keys.showTab))
    private var showReaderTab: Bool = false

    public var body: some View {
        routed
            // Rebuild the entire view tree when the active profile changes —
            // every screen holds state derived from the previously open
            // collection. `.id(_:)` sets identity for `routed` and its
            // subtree only; it does not touch state held on `RootView`
            // itself, so `pendingReviewDeckId` needs the explicit clear
            // below.
            .id(CollectionLifecycle.shared.presentationID)
            .onChange(of: accountStore.selectedID) {
                pendingReviewDeckId = nil
                wordSheet = nil
            }
            .task {
                // The app was closed in the middle of chosen cards.
                guard AmgiRoot.startupError == nil, (try? await deckClient.endLeftRound()) == true else { return }
                store.invalidateAll()
            }
            .task(id: store.generation) {
                guard AmgiRoot.startupError == nil else { return }
                await wordSpotlight.refresh()
            }
            .task(id: store.generation) {
                // Nobody waits for it, so everything else comes first.
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, context != .test, AmgiRoot.startupError == nil else { return }
                await formulas.refresh()
            }
            .onChange(of: wordSpotlight.pendingLink, initial: true) { _, link in
                guard let link else { return }
                wordSheet = .word(link)
                wordSpotlight.pendingLink = nil
            }
            .onChange(of: scenePhase) { oldPhase, newPhase in
                if newPhase == .background, context != .test, AmgiRoot.startupError == nil {
                    BackupKeeper.shared.goesAway()
                }
                if newPhase == .active {
                    Task { await writeWidgetSnapshot() }
                    Task { await wordSpotlight.refreshIfNeeded() }
                }
                // A suspended app can resume past the scheduler's day
                // rollover; due counts and today's stats would otherwise
                // stay frozen until the next mutation (#64).
                if oldPhase == .background, newPhase != .background {
                    refreshIfDayRolledOver()
                }
            }
            .onOpenURL { url in
                if url.isFileURL {
                    if SharedFiles.fits(url) { Task { await SharedFiles.shared.take(url) } } else { openedFile = url }
                    return
                }
                if let link = ComputerLink(url: url) {
                    computerLinks.link = link
                    return
                }
                if let link = WordSpotlightLink(url: url) {
                    wordSheet = .word(link)
                    return
                }
                if url.scheme == "amgi", url.host == "word-settings" {
                    wordSheet = .settings
                    return
                }
                guard url.scheme == "amgi",
                      url.host == "review",
                      let deckIdStr = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                          .queryItems?.first(where: { $0.name == "deckId" })?.value,
                      let deckId = Int64(deckIdStr)
                else { return }
                pendingReviewDeckId = DeckID(deckId)
            }
            .sheet(item: $wordSheet) { spotlightSheet($0) }
            .sheet(item: Binding(get: { computerLinks.isWatched ? nil : computerLinks.link }, set: { computerLinks.link = $0 })) { ComputerLinkSheet(link: $0) }
            .themedRoot()
            .environment(\.appFont, AppFont(rawValue: appFontRaw) ?? .system)
    }

    private func spotlightSheet(_ destination: WordSpotlightSheet) -> some View {
        NavigationStack {
            Group {
                switch destination {
                case .settings: WordSpotlightSettingsView()
                case .word(let link): WordSpotlightDetailView(link: link)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { wordSheet = nil }
                        .accessibilityIdentifier("wordSpotlight.dismiss")
                }
            }
        }
    }

    @ViewBuilder
    private var routed: some View {
        if let startupError = AmgiRoot.startupError {
            StartupErrorView(message: startupError)
        } else if onboardingCompleted {
            main
        } else {
            OnboardingView()
        }
    }

    private func endRound() {
        guard let round = closingRound else { return }
        closingRound = nil
        rounds.end(round)
    }

    private func refreshIfDayRolledOver() {
        let now = Date()
        guard AnkiDay.shouldRefreshOnResume(
            lastLoad: lastLoad, now: now,
            rolloverHour: WidgetSnapshotStore.read(deckId: 0)?.forecast?.rolloverHour
        ) else { return }
        lastLoad = now
        store.invalidateAll()
        refreshID = UUID()
    }

    private var main: some View {
        MainTabView(
            refreshID: refreshID,
            showReaderTab: showReaderTab,
            onImport: { showImport = true },
            onStudy: { pendingReviewDeckId = $0 }
        )
        .alert(
            L("Couldn't switch profile"),
            isPresented: $accountStore.hasSwitchFailure
        ) {
            Button(L("OK"), role: .cancel) { accountStore.switchFailure = nil }
        } message: {
            Text(accountStore.switchFailure ?? "")
        }
        // still drives the tabs not yet on CollectionStore
        .syncFlow { refreshID = UUID() }
        .deckImport(isPresented: $showImport, file: $openedFile) {
            store.invalidateAll()
            refreshID = UUID()
        }
        .fullScreenCover(item: $pendingReviewDeckId, onDismiss: endRound) { deckId in
            ReviewView(deckId: deckId) {
                closingRound = deckId
                pendingReviewDeckId = nil
                Task {
                    // Only chosen cards have a round to end.
                    try? await deckClient.endRound(deckId)
                    store.invalidateAll()
                    refreshID = UUID()
                }
            }
        }
        .environment(\.lookupPopup, ReaderLookupPopup())
        .environment(\.cardPreview, ReviewCardPreview())
        .environment(\.cardSlides, SubjectCardSlides())
        .environment(\.dictionarySettings, ReaderDictionarySettings())
    }
}

private enum WordSpotlightSheet: Identifiable {
    case settings
    case word(WordSpotlightLink)

    var id: String {
        switch self {
        case .settings: "settings"
        case .word(let link): link.url?.absoluteString ?? "word"
        }
    }
}
