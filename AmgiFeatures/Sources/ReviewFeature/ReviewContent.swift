//
//  ReviewContent.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import SwiftUI
import AmgiCardWeb
import Theme
import UI
import AppCore
import AppShared
import AnkiClients
import AnkiKit
import Dependencies
import BrowseFeature
import TemplatesFeature
import Sharing
import ReviewCore
import SwiftUINavigation

// MARK: - Content

/// Pure render surface for a review session: the card/finished views,
/// toolbar, and edit/lookup sheets. Takes the session read-only plus pref
/// values and sheet bindings — no lifecycle, so a `#Preview` renders it
/// with a stub session and no backend.
struct ReviewContent: View {
    @Bindable var session: ReviewSession
    let showRemainingDays: Bool
    let cardContentAlignment: String
    let tapLookup: Bool
    var hasDictionary = false
    let showNextReviewTime: Bool
    @Binding var destination: ReviewDestination?
    let onDismiss: () -> Void

    @Environment(\.palette) private var palette
    /// Supplied by the app root — see `EnvironmentValues.lookupPopup`. Keeping
    /// the popup itself out of this target is what keeps it off the Cxx chain.
    @Environment(\.lookupPopup) private var lookupPopup
    @State private var cardActions = CardContextMenuModel()
    @State private var confirmDeleteNote = false
    @State private var lookupHighlight = LookupHighlight()
    @State private var ink = InkModel()
    /// Supplied by the app root, as the popup is.
    @Environment(\.cardSlides) private var cardSlides
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Shared(.appStorage(ReviewPreferences.Keys.showsSlide)) private var keepsSlide = false
    @State private var hasSlides = false
    /// On an iPhone the slide comes over the card, once.
    @State private var showsSlideSheet = false
    /// The card on screen has no slide.
    @State private var isSlideMissing = false
    /// The card whose slide is looked for by hand.
    @State private var searchedSlide: NoteID?
    @State private var isReadingDocument = false
    @State private var showsEarlier = false
    @State private var hasEarlier = false
    @State private var hasWriting = false
    /// The card and the own writing, on each other.
    @State private var showsOverlay = false
    /// What was chosen for a missed card, once its sheet is gone.
    @State private var afterMissed: (() -> Void)?
    @State private var missedSlide: NoteID?
    @Dependency(\.cardClient) private var cardClient
    @State private var isWide = true
    @Shared(.appStorage(ReviewPreferences.Keys.breakAfter)) private var breakAfter = ReviewPreferences.breakAfter
    @State private var clock = BreakClock()
    @State private var isOnBreak = false

    private var showsCard: Bool { !session.isFinished && !isOnBreak }
    private var isCompact: Bool { sizeClass == .compact }
    private var showsSlide: Bool { hasSlides && keepsSlide && sizeClass != .compact }

    private var keyboardActive: Bool {
        !isOnBreak && !isReadingDocument && !showsSlideSheet && !showsOverlay && session.missedCard == nil && destination == nil && !confirmDeleteNote && !cardActions.isPresenting
    }

    private var matchesCard: Bool {
        guard session.startError == nil, showsCard,
              session.currentCardId != nil else { return false }
        if ink.placement != .card, case .native = session.resolvedMode { return false }
        return session.cardChromeColor != .clear
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showRemainingDays && session.startError == nil {
                    ReviewProgressBar(session: session)
                }

                if let startError = session.startError {
                    ReviewStartFailureView(message: startError) { session.start() }
                } else if session.isFinished {
                    ReviewFinishedView(session: session, onDone: onDismiss)
                } else if isOnBreak {
                    BreakView(clock: clock, onGoOn: endBreak, onStop: onDismiss)
                } else {
                    cardAndSlide
                }
            }
            .background(matchesCard ? session.cardChromeColor : palette.background)
            .onChange(of: session.sessionStats.reviewed) { old, new in
                guard new > old else { return }
                clock.answered()
                isOnBreak = clock.isDue(after: breakAfter)
            }
            // The card before the break is wanted back.
            .onChange(of: session.undoneCount) { if isOnBreak { endBreak() } }
            .reviewHaptics(session: session)
            .reviewStudyNotice(session.studyNotice)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Close"), systemImage: "xmark", action: onDismiss)
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .principal) {
                    ReviewTitle(session: session, showsPosition: showRemainingDays)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ReviewUndoButton(session: session, shortcutEnabled: keyboardActive)
                    if hasSlides, showsCard, sizeClass != .compact { slideButton }
                    if showsCard { InkMenu(ink: ink) }
                    if !isOnBreak {
                        CardActionsMenu(
                            session: session,
                            cardActions: cardActions,
                            showsLookup: hasDictionary,
                            onShowSlide: hasSlides && sizeClass == .compact ? { showsSlideSheet = true } : nil,
                            onShowEarlier: hasEarlier ? { showsEarlier = true } : nil,
                            onCompare: hasWriting ? { showsOverlay = true } : nil,
                            destination: $destination,
                            confirmDeleteNote: $confirmDeleteNote
                        )
                    }
                }
            }
            .cardActionPresentations(
                model: cardActions,
                cardId: session.currentCardId,
                noteId: session.currentNote?.id,
                confirmDeleteNote: $confirmDeleteNote,
                onAction: { session.respondToCardAction($0) }
            )
            .onChange(of: session.refreshCount) {
                // An undone flag or an edit can change what the menu shows.
                guard let cardId = session.currentCardId else { return }
                Task { await cardActions.load(cardId: cardId, noteId: session.currentNote?.id) }
            }
            .cardChromeToolbar(session: session, enabled: matchesCard)
            .onChange(of: session.showAnswer, initial: true) { _, isShown in lookForWriting(isShown) }
            .onChange(of: session.currentCardId) {
                showsEarlier = false
                searchedSlide = nil
            }
            .modifier(StudyHelp(
                session: session, isCompact: isCompact, showsEarlier: $showsEarlier, showsOverlay: $showsOverlay, missedSlide: $missedSlide,
                earlier: { earlierAnswers }, overlay: { overlay }, missed: { missedSheet($0) }, slide: { missedSlidePanel($0) },
                afterMissed: runAfterMissed
            ))
            .sheet(item: $destination.editNote) { note in
                NoteEditingDestinationView(note: note) {
                    Task { await session.refreshAfterEdit() }
                }
            }
            .sheet(item: $destination.editTemplate) { target in
                TemplateEditorView(
                    notetypeId: target.notetypeId,
                    previewNoteId: session.currentNote?.id,
                    initialTemplateIndex: target.ordinal,
                    mode: .currentCard,
                    onSaved: { await session.refreshAfterEdit() }
                )
            }
            .task { hasSlides = await cardSlides?.hasSlides() == true }
            .sheet(isPresented: $showsSlideSheet) {
                slide(isRevealed: true) { showsSlideSheet = false }
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: Binding($destination.lookup), onDismiss: { lookupHighlight.clear() }) {
                if let lookupPopup {
                    lookupPopup.popup(
                        query: destination.lookupText ?? "",
                        onMatched: { lookupHighlight.show(matched: $0) },
                        onDismiss: { destination = nil }
                    )
                }
            }
        }
    }
}

private extension ReviewContent {
    func endBreak() {
        isOnBreak = false
        clock = BreakClock()
        session.restartTimer()
    }
}

// MARK: - Slide

private extension ReviewContent {
    /// The card stays the first child in both layouts, so that the slide never
    /// rebuilds its web view.
    var cardAndSlide: some View {
        let looksForSlide = searchedSlide != nil && searchedSlide == session.currentNote?.id
        // A card without a slide has all the room.
        let isAlone = isSlideMissing && !looksForSlide
        let isBeside = isWide && !(showsSlide && isAlone && !(showsEarlier && !isCompact))
        let layout = isBeside ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return layout {
            ReviewCardArea(
                session: session,
                cardContentAlignment: cardContentAlignment,
                tapLookup: tapLookup,
                showNextReviewTime: showNextReviewTime,
                lookupHighlight: lookupHighlight,
                shortcutsEnabled: keyboardActive,
                ink: ink,
                lookupQuery: $destination.lookupText
            )
            if showsEarlier, !isCompact {
                palette.separator.frame(width: isWide ? 1 : nil, height: isWide ? nil : 1)
                earlierAnswers.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if showsSlide {
                if !isAlone { palette.separator.frame(width: isBeside ? 1 : nil, height: isBeside ? nil : 1) }
                slide(
                    isRevealed: session.showAnswer || looksForSlide,
                    isMissing: Binding(get: { isAlone }, set: { isSlideMissing = $0 })
                ) {
                    if looksForSlide, isSlideMissing { searchedSlide = nil } else { $keepsSlide.withLock { $0 = false } }
                }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
    }

    @ViewBuilder
    func slide(isRevealed: Bool, isMissing: Binding<Bool>? = nil, onClose: @escaping () -> Void) -> some View {
        if let cardSlides, let note = session.currentNote?.id {
            cardSlides.panel(note: note, isRevealed: isRevealed, isCovering: $isReadingDocument, isMissing: isMissing, onClose: onClose)
                .frame(maxWidth: .infinity, maxHeight: isMissing?.wrappedValue == true ? 0 : .infinity)
        }
    }

    // MARK: Help

    /// Looked up when the answer appears: before, both would give it away.
    func lookForWriting(_ isShown: Bool) {
        hasWriting = isShown && ink.hasWriting
        hasEarlier = isShown && session.currentCardId.map { !ink.earlierAnswers(of: $0).isEmpty } == true
    }

    @ViewBuilder
    var earlierAnswers: some View {
        if let card = session.currentCardId {
            EarlierAnswersPanel(card: card, book: ink.book) { showsEarlier = false }
        }
    }

    var overlay: some View {
        AnswerOverlay(
            html: session.backHTML, css: session.cardCSS, ordinal: session.currentCardOrdinal, drawing: ink.writing,
            style: session.cardChromeColor == .clear ? (colorScheme == .dark ? .dark : .light) : (session.cardChromeIsDark ? .dark : .light)
        )
    }

    func missedSheet(_ card: MissedCard) -> some View {
        MissedCardSheet(card: card, hasSlides: hasSlides) { choice in
            afterMissed = {
                switch choice {
                case .edit: destination = .editNote(card.note)
                case .slide: missedSlide = card.note.id
                case .pause: change(.setDueDate("7"), card)
                case .bringBack: change(.unsuspend, card)
                }
            }
        }
    }

    @ViewBuilder
    func missedSlidePanel(_ note: NoteID) -> some View {
        cardSlides?.panel(note: note, isRevealed: true, isCovering: $isReadingDocument, isMissing: nil) { missedSlide = nil }
    }

    func runAfterMissed() {
        afterMissed?()
        afterMissed = nil
    }

    func change(_ change: CardChange, _ card: MissedCard) {
        Task {
            do {
                try await cardClient.change(change, [card.id])
                session.requeueAfterCardRemoval()
            } catch {
                session.requeueError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    var slideButton: some View {
        if showsSlide, isSlideMissing, searchedSlide == nil || searchedSlide != session.currentNote?.id {
            Menu {
                Section(L("No Slide for This Card")) {
                    Button(L("Look for It Myself"), systemImage: "doc.text.magnifyingglass") { searchedSlide = session.currentNote?.id }
                    Button(L("Hide the Slides"), systemImage: "eye.slash") { $keepsSlide.withLock { $0 = false } }
                }
            } label: {
                Label(L("Slide"), systemImage: "doc.questionmark")
            }
            .accessibilityIdentifier("review.slide")
        } else {
            Toggle(L("Slide"), systemImage: "doc.text.image", isOn: Binding(
                get: { keepsSlide }, set: { new in $keepsSlide.withLock { $0 = new } }
            ))
            .accessibilityIdentifier("review.slide")
        }
    }
}

// MARK: - Toolbar chrome

extension EnvironmentValues {
    @Entry var reviewChromeForeground: Color? = nil
}

private struct CardChromeToolbar: ViewModifier {
    let session: ReviewSession
    let enabled: Bool

    func body(content: Content) -> some View {
        let foreground: Color? = enabled ? (session.cardChromeIsDark ? .white : .black) : nil
        content
            .environment(\.reviewChromeForeground, foreground)
            .toolbarBackground(
                enabled ? session.cardChromeColor : Color.clear,
                for: .navigationBar
            )
            .toolbarBackground(
                enabled ? .visible : .automatic,
                for: .navigationBar
            )
            .toolbarColorScheme(
                enabled ? (session.cardChromeIsDark ? .dark : .light) : nil,
                for: .navigationBar
            )
    }
}

private struct ReviewHaptics: ViewModifier {
    let session: ReviewSession

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(trigger: session.answerTapCount) { _, _ in
                session.tappedRating == .again
                    ? .impact(weight: .medium)
                    : .impact(weight: .light)
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: session.undoneCount)
            .sensoryFeedback(trigger: session.isFinished) { _, finished in
                finished ? .success : nil
            }
            // A take-out gets its own quiet channel — `.selection`, distinct
            // from the answer's impact and undo's soft impact. Arrival only:
            // the caption leaving on its own must not buzz again.
            .sensoryFeedback(trigger: session.studyNotice) { _, notice in
                notice != nil ? .selection : nil
            }
    }
}

/// Acknowledgment for a re-queue: a brief caption pinned to the bottom edge on
/// the house's bottom-overlay shape, with nothing to tap: Undo is in the toolbar.
private struct ReviewStudyNoticeOverlay: ViewModifier {
    let notice: ReviewSession.StudyNotice?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let notice {
                    ReviewStudyNotice(message: notice.caption)
                        .transition(AmgiMotion.slide(from: .bottom))
                }
            }
            // Momentum, as with the sync toast: it arrives from off-screen, so a
            // little overshoot reads as thrown up from the edge.
            .animation(AmgiMotion.momentum, value: notice)
    }
}

private struct ReviewStudyNotice: View {
    let message: String

    @Environment(\.palette) private var palette

    var body: some View {
        Text(message)
            .amgiFont(.body)
            .foregroundStyle(palette.textSecondary)
            .padding(.horizontal, AmgiSpacing.lg)
            .padding(.vertical, AmgiSpacing.sm)
            .amgiMaterial(.light, in: Capsule())
            .amgiMaterialElevation(Capsule(), radius: AmgiRadius.small, y: 2, opacity: 0.12)
            .padding(.bottom, AmgiSpacing.md)
    }
}

private extension View {
    func cardChromeToolbar(session: ReviewSession, enabled: Bool) -> some View {
        modifier(CardChromeToolbar(session: session, enabled: enabled))
    }

    func reviewHaptics(session: ReviewSession) -> some View {
        modifier(ReviewHaptics(session: session))
    }

    func reviewStudyNotice(_ notice: ReviewSession.StudyNotice?) -> some View {
        modifier(ReviewStudyNoticeOverlay(notice: notice))
    }
}

private extension ReviewSession {
    /// One rule for every card-menu action: whatever reports `shouldAdvance`
    /// took a card out of study, so the session re-queues. Flag and mark report
    /// `false` and leave the card in front of the user.
    func respondToCardAction(_ shouldAdvance: Bool) {
        guard shouldAdvance else {
            Task { await noteChange() }
            return
        }
        requeueAfterCardRemoval()
    }
}

private extension ReviewSession.StudyNotice {
    /// The claim in words. Singular or plural, because the number is the one the
    /// deck no longer yields — a `StudyNotice` only ever exists when it is at
    /// least one.
    var caption: String {
        cardsTakenOutOfStudyCount == 1
            ? L("Card taken out of study")
            : L("\(cardsTakenOutOfStudyCount) cards taken out of study")
    }
}

// MARK: - Toolbar items

/// The deck, and how far the session is.
private struct ReviewTitle: View {
    let session: ReviewSession
    let showsPosition: Bool

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        VStack(spacing: 0) {
            Text(DeckInfo.title(of: session.deckName))
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(chromeForeground ?? palette.textPrimary)
            if session.currentCardId != nil, !session.isFinished {
                HStack(spacing: AmgiSpacing.xs) {
                    if showsPosition {
                        let position = session.cardPosition
                        Text("Card \(position) of \(max(session.sessionTotal, 1))", bundle: .module)
                            .contentTransition(.numericText())
                            .animation(AmgiMotion.quick, value: position)
                    }
                    if session.options.showsTimer {
                        if showsPosition { Text(verbatim: "·") }
                        AnswerTimer(session: session)
                    }
                }
                .amgiFont(.caption)
                .monospacedDigit()
                .foregroundStyle(chromeForeground ?? palette.textSecondary)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The seconds spent on the card, up to the most the preset counts.
private struct AnswerTimer: View {
    let session: ReviewSession

    var body: some View {
        let stopped = session.options.stopsTimerOnAnswer ? session.answerShownAt : nil
        TimelineView(.periodic(from: session.cardShownAt, by: 1)) { context in
            let seconds = Int((stopped ?? context.date).timeIntervalSince(session.cardShownAt))
            Text(
                Duration.seconds(min(max(seconds, 0), session.options.maxAnswerSeconds)),
                format: .time(pattern: .minuteSecond)
            )
        }
        .accessibilityHidden(true)
    }
}

private struct ReviewUndoButton: View {
    let session: ReviewSession
    let shortcutEnabled: Bool

    var body: some View {
        Button(L("Undo"), systemImage: "arrow.uturn.backward") { session.undo() }
            .disabled(!session.canUndo)
            .keyboardShortcut(shortcutEnabled ? KeyboardShortcut("z", modifiers: .command) : nil)
    }
}

// MARK: - Card actions

private struct CardActionsMenu: View {
    let session: ReviewSession
    let cardActions: CardContextMenuModel
    let showsLookup: Bool
    /// `nil` where the toolbar has a button for it.
    let onShowSlide: (() -> Void)?
    /// `nil` when nothing was written on the card before.
    let onShowEarlier: (() -> Void)?
    /// `nil` without own writing.
    let onCompare: (() -> Void)?
    @Binding var destination: ReviewDestination?
    @Binding var confirmDeleteNote: Bool

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        Menu {
            if let cardId = session.currentCardId {
                CardFlagPicker(
                    model: cardActions,
                    cardId: cardId,
                    onAction: { session.respondToCardAction($0) }
                )
            }

            Section {
                Button {
                    destination = session.currentNote.map(ReviewDestination.editNote)
                } label: {
                    Label(L("Edit Card"), systemImage: "pencil")
                }
                .disabled(session.currentNote == nil)

                Button {
                    destination = session.currentTemplateTarget.map(ReviewDestination.editTemplate)
                } label: {
                    Label(L("Edit Template"), systemImage: "square.and.pencil")
                }
                .disabled(session.currentTemplateTarget == nil)

                if let onShowSlide {
                    Button(L("Show the Slide"), systemImage: "doc.text.image", action: onShowSlide)
                }

                if let onShowEarlier {
                    Button(L("My Earlier Answers"), systemImage: "clock.arrow.circlepath", action: onShowEarlier)
                        .accessibilityIdentifier("review.showEarlier")
                }
                if let onCompare {
                    Button(L("Lay My Writing over the Answer"), systemImage: "square.on.square", action: onCompare)
                        .accessibilityIdentifier("review.compare")
                }

                if showsLookup {
                    // Empty initial query opens the popup focused for typing.
                    Button(L("Look Up…"), systemImage: "character.book.closed") { destination = .lookup("") }
                }

                Button {
                    if session.isAudioPlaying {
                        session.bumpStopAudioRequest()
                    } else {
                        session.bumpReplayRequest()
                    }
                } label: {
                    Label(
                        session.isAudioPlaying ? L("Stop Audio") : L("Replay Audio"),
                        systemImage: session.isAudioPlaying ? "pause.circle" : "play.circle"
                    )
                }
                .disabled(session.currentNote == nil)
            }

            if let cardId = session.currentCardId {
                CardActionSections(
                    model: cardActions,
                    cardId: cardId,
                    noteId: session.currentNote?.id,
                    infoTitle: L("Why This Card Now?"),
                    confirmDeleteNote: $confirmDeleteNote,
                    onAction: { session.respondToCardAction($0) }
                )
            }
        } label: {
            Image(systemName: "ellipsis")
                .foregroundStyle(
                    cardActions.currentFlag == 0
                        ? (chromeForeground ?? palette.accent)
                        : CardFlag.color(cardActions.currentFlag)
                )
        }
        .accessibilityLabel(L("Card actions"))
    }
}

// MARK: - Progress

private struct ReviewProgressBar: View {
    let session: ReviewSession

    @Environment(\.palette) private var palette
    @Environment(\.reviewChromeForeground) private var chromeForeground

    var body: some View {
        let fraction = min(max(session.progressFraction, 0), 1)
        ProgressView(value: fraction)
            .tint(chromeForeground ?? palette.accent)
            .animation(AmgiMotion.standard, value: fraction)
            .accessibilityHidden(true)   // the title says "Card 3 of 20"
    }
}

// MARK: - Terminal states

private struct ReviewStartFailureView: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(L("Couldn't Start Reviewing"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button(L("Try Again"), action: onRetry)
                .buttonStyle(AmgiPrimaryButtonStyle())
        }
    }
}

private struct ReviewFinishedView: View {
    let session: ReviewSession
    let onDone: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        ContentUnavailableView {
            Label {
                Text("Congratulations!", bundle: .module)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(palette.positive)
            }
        } description: {
            Text("You've reviewed \(session.sessionStats.reviewed) cards", bundle: .module)
            if session.sessionStats.reviewed > 0 {
                Text("Accuracy: \(Int(session.sessionStats.accuracy * 100))%", bundle: .module)
                Text("Time: \(timeText(seconds: session.sessionStats.totalTimeMs / 1000))", bundle: .module)
            }
            if let outlook = session.outlook {
                ForEach(reasons(outlook), id: \.self) { Text($0) }
            }
        } actions: {
            Button(L("Done"), action: onDone)
                .buttonStyle(AmgiPrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Why there is nothing left, and when there will be.
    private func reasons(_ outlook: StudyOutlook) -> [String] {
        var reasons: [String] = []
        // The engine answers one day when no learning card is waiting.
        if outlook.learningCount > 0, outlook.secondsUntilNextLearning < 86_400 {
            reasons.append(L("The next learning card is due in \(timeText(seconds: outlook.secondsUntilNextLearning))."))
        }
        if outlook.hasMoreNew || outlook.hasMoreReviews {
            reasons.append(L("Today's limit is reached. Custom Study on the deck's page shows more cards."))
        }
        if outlook.hasBuried {
            reasons.append(L("Cards related to the ones you studied are kept for tomorrow."))
        }
        return reasons
    }

    private func timeText(seconds: Int) -> String {
        Duration.seconds(max(seconds, 1)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 1))
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Question") {
    ReviewContent(
        session: .preview(showAnswer: false),
        showRemainingDays: true,
        cardContentAlignment: CardWebViewContentAlignment.center.rawValue,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}

#Preview("Answer") {
    ReviewContent(
        session: .preview(showAnswer: true),
        showRemainingDays: true,
        cardContentAlignment: CardWebViewContentAlignment.center.rawValue,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}

#Preview("Finished") {
    ReviewContent(
        session: .preview(isFinished: true),
        showRemainingDays: true,
        cardContentAlignment: CardWebViewContentAlignment.center.rawValue,
        tapLookup: true,
        showNextReviewTime: true,
        destination: .constant(nil),
        onDismiss: {}
    )
}
#endif
