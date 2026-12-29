//
//  ReviewSession.swift
//  ReviewCore
//
//  Created by Vladimir Gusev on 27.03.2026.
//

import OSLog
public import SwiftUI
import AppCore
#if canImport(UIKit)
import UIKit
#endif
public import AmgiCardWeb
import AnkiClients
public import AnkiKit
import AnkiServices
import Dependencies
import Foundation

public enum ResolvedRenderMode: Equatable, Sendable {
    case native(front: NativeCardContent, back: NativeCardContent)
    case html
}

/// How many cards the session asks the engine to gather at a time.
///
/// File scope rather than a static of the class: every gather happens inside a
/// `Task.detached`, and a MainActor-isolated static is not reachable from there.
private let queueFetchLimit: Int32 = 200

@Observable @MainActor
public final class ReviewSession {
    public let deckId: DeckID

    @ObservationIgnored @Dependency(\.decksService) var decks
    @ObservationIgnored @Dependency(\.schedulerService) var scheduler
    @ObservationIgnored @Dependency(\.cardRenderingService) var cardRendering
    @ObservationIgnored @Dependency(\.collectionService) var collection
    @ObservationIgnored @Dependency(\.notesService) var notes
    @ObservationIgnored @Dependency(\.notetypesService) var notetypes
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient

    public private(set) var frontHTML: String = ""
    public private(set) var backHTML: String = ""
    public private(set) var cardCSS: String = ""
    public private(set) var showAnswer: Bool = false
    public private(set) var sessionStats: SessionStats = .init()
    public private(set) var remainingCounts: DeckCounts = .zero
    public private(set) var deckName: String = ""
    public private(set) var isFinished: Bool = false
    public var canUndo: Bool { !undoSteps.isEmpty }
    public private(set) var nextIntervals: [Rating: String] = [:]
    public private(set) var replayRequestID: Int = 0       // plumbed; consumer is PR 1b
    public private(set) var stopAudioRequestID: Int = 0    // plumbed; consumer is PR 1b
    public private(set) var isAudioPlaying: Bool = false
    /// Whether the card has a recording, or words that the iPad reads out.
    public var hasSound: Bool {
        [frontHTML, backHTML].contains { side in ["[sound:", "[anki:tts", "<audio"].contains { side.contains($0) } }
    }
    public private(set) var currentNote: NoteRecord?
    public private(set) var cardChromeColor: Color = .clear
    public private(set) var cardChromeIsDark: Bool = false
    public private(set) var resolvedMode: ResolvedRenderMode = .html
    public private(set) var answerTapCount: Int = 0
    public private(set) var tappedRating: Rating = .good
    public private(set) var undoneCount: Int = 0
    /// Rises when the card on screen was read again without leaving it.
    public private(set) var refreshCount: Int = 0

    /// What the deck's preset says about the card on screen.
    public private(set) var options = StudyOptions()
    /// For the on-screen timer; the time saved with an answer has its own clock.
    public private(set) var cardShownAt: Date = .now
    public private(set) var answerShownAt: Date?
    /// Why nothing is left, once the session is finished.
    public private(set) var outlook: StudyOutlook?

    /// The steps of the answer. The last one is never a hint.
    private var answerSteps: [String] = []
    public private(set) var hintsShown = 0
    /// Set when the card that was just answered deserves a second look.
    public var missedCard: MissedCard?

    public private(set) var isAdvancing: Bool = false
    public var answerError: String?
    public private(set) var startError: String?
    /// A re-queue whose re-gather failed. Unlike a failed answer there is nothing
    /// to roll back: the card stays on screen and the counts stay where the
    /// engine last said they were. Surfaced, never swallowed.
    public var requeueError: String?
    /// What the last re-queue may tell the user, or nil when it may say nothing.
    public private(set) var studyNotice: StudyNotice?

    var reviewStartTime: ContinuousClock.Instant = .now
    var cardQueue: [QueuedReviewCard] = []
    var currentQueuedCard: QueuedReviewCard?
    @ObservationIgnored private var optionsByDeck: [DeckID: StudyOptions] = [:]
    /// The changes made in this session, oldest first, by the engine's own step
    /// number. `rating` is nil for everything that is not an answer: a flag, an
    /// edit, a card taken out of study.
    private var undoSteps: [(step: UInt32, rating: Rating?, timeMs: Int, card: CardID?)] = []
    private var lastKnownStep: UInt32 = 0
    private var preparedNext: (id: CardID, card: PreparedCard)?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    private var studyNoticeSequence: Int = 0
    @ObservationIgnored private var studyNoticeDismissTask: Task<Void, Never>?
    /// A take-out asked for while a transition was in flight. The engine-side
    /// action has already landed, so the session's re-read waits for that
    /// transition rather than being dropped — see `finishTransition`.
    @ObservationIgnored private var pendingRequeue = false

    /// How long the take-out caption stays up: the same beat as the sync toast's
    /// success message, long enough to read and gone before it becomes chrome.
    private static let studyNoticeDisplay: Duration = .seconds(2)

    var renderedFrontHTML: String = ""
    var renderedBackHTML: String = ""
    var typedAnswerState: TypedAnswerState?
    public var typedAnswer: String = ""

    // MARK: - Computed

    public var isTypedAnswerCard: Bool {
        typedAnswerState?.expected.isEmpty == false
    }

    public var requiresTypedAnswerInput: Bool {
        isTypedAnswerCard && !showAnswer
    }

    /// 0 when the answer is a single step.
    public var hintCount: Int { max(answerSteps.count - 1, 0) }

    /// The first steps of the answer, as many as were asked for.
    public var hintHTML: String { answerSteps.prefix(hintsShown).joined() }

    public var currentCardOrdinal: UInt32 {
        UInt32(max(0, currentQueuedCard?.card.ord ?? 0))
    }

    public struct TemplateTarget: Identifiable, Equatable, Sendable {
        public let notetypeId: NotetypeID
        public let ordinal: Int

        public var id: String { "\(notetypeId.rawValue)-\(ordinal)" }
    }

    public var currentTemplateTarget: TemplateTarget? {
        guard let card = currentQueuedCard?.card, let note = currentNote else { return nil }
        return TemplateTarget(notetypeId: note.mid, ordinal: Int(card.ord))
    }

    public var currentCardId: CardID? {
        currentQueuedCard?.card.id
    }

    // MARK: - Session progress

    public var sessionTotal: Int {
        sessionStats.reviewed + remainingCounts.total
    }

    public var cardPosition: Int {
        min(sessionStats.reviewed + 1, max(sessionTotal, 1))
    }

    public var progressFraction: Double {
        sessionTotal > 0 ? Double(sessionStats.reviewed) / Double(sessionTotal) : 0
    }

    var currentFlag: UInt32 {
        UInt32(max(0, currentQueuedCard?.card.flags ?? 0)) & 0b111
    }

    @ObservationIgnored public private(set) lazy var mediaFolder: URL? = {
        @Dependency(\.mediaClient) var mediaClient
        return mediaClient.folderURL()
    }()

    // MARK: - Init

    public init(deckId: DeckID) {
        self.deckId = deckId
    }

    // MARK: - Public interface

    public func start() {
        guard !isAdvancing else { return }
        isAdvancing = true
        startError = nil
        // Resolve the Sendable service facades here, in the caller's
        // dependency scope, then hand them to the off-actor work.
        let decks = self.decks
        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let cardRendering = self.cardRendering
        let deckId = self.deckId
        Task {
            defer { finishTransition() }
            do {
                let (queue, name) = try await Task.detached { () -> (QueuedCardsResult, String) in
                    try decks.setCurrentDeck(deckId)
                    let name = (try? decks.getCurrentDeck().name) ?? ""
                    return (try scheduler.getQueuedCards(queueFetchLimit), name)
                }.value
                deckName = name
                applyFreshGather(queue)
                Log.review.info("Started with \(self.cardQueue.count) cards, counts: new=\(queue.newCount) learn=\(queue.learningCount) review=\(queue.reviewCount)")
                await advanceToNextCard(notes: notes, notetypes: notetypes, cardRendering: cardRendering)
            } catch {
                // NOT isFinished: that is the "queue ran dry" state and drives
                // the congratulations surface plus a success haptic. A start
                // failure gets its own state and a retry.
                Log.review.error("Start failed: \(error)")
                startError = error.localizedDescription
            }
        }
    }

    public func showHint() {
        guard !showAnswer, hintsShown < hintCount else { return }
        hintsShown += 1
    }

    /// The time of a break doesn't count for the card that waited.
    public func restartTimer() {
        cardShownAt = .now
        reviewStartTime = .now
    }

    /// Flips to the answer side immediately. For typed-answer cards the diff
    /// is computed off the main actor and substituted when it lands — the
    /// `compareAnswer` FFI call used to run inline here, blocking the main
    /// thread at the exact moment of the tap.
    public func revealAnswer() {
        guard !showAnswer else { return }
        backHTML = strippingTypedAnswerPlaceholders(from: renderedBackHTML)
        showAnswer = true
        answerShownAt = .now

        guard let state = typedAnswerState else { return }
        let typed = typedAnswer
        let rendered = renderedBackHTML
        let cardRendering = self.cardRendering
        let cardId = currentCardId
        Task {
            let html = await Task.detached {
                typedAnswerBackHTML(
                    state: state,
                    typedAnswer: typed,
                    renderedBackHTML: rendered,
                    cardRendering: cardRendering
                )
            }.value
            // The card can advance while the diff is in flight; don't paste a
            // stale answer over the new card.
            guard cardId == currentCardId, showAnswer else { return }
            backHTML = html
        }
    }

    public func answer(rating: Rating) {
        guard !isAdvancing, let queued = currentQueuedCard else { return }
        isAdvancing = true

        // ContinuousClock, not Date: a backwards wall-clock adjustment
        // (NTP correction, manual change) mid-review made this negative,
        // and UInt32(negative) traps. The preset caps the time, so a card
        // left open over lunch doesn't count as an hour of study.
        let elapsed = reviewStartTime.duration(to: .now)
        let elapsedMs = elapsed.components.seconds * 1000
            + elapsed.components.attoseconds / 1_000_000_000_000_000
        let timeSpent = UInt32(min(max(elapsedMs, 0), Int64(options.maxAnswerSeconds) * 1000))
        let cardId = queued.card.id
        let states = queued.states
        let collection = self.collection
        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let cardRendering = self.cardRendering

        answerTapCount += 1
        tappedRating = rating

        // The interval brackets the whole tap-to-next-card wait, not the
        // synchronous prologue above: the scheduler round-trip and the
        // advance are what the user actually waits on.
        Task {
            defer { finishTransition() }
            await AppSignpost.measure("AnswerCard") {
                do {
                    let (step, queue) = try await Task.detached { () -> (UInt32?, QueuedCardsResult) in
                        try scheduler.answerReviewCard(cardId, rating, timeSpent, states)
                        let step = try? collection.lastStep()
                        return (step, try scheduler.getQueuedCards(queueFetchLimit))
                    }.value

                    answerError = nil
                    sessionStats.reviewed += 1
                    if rating != .again { sessionStats.correct += 1 }
                    sessionStats.totalTimeMs += Int(timeSpent)
                    recordUndoStep(step, rating: rating, timeMs: Int(timeSpent), card: cardId)
                    if rating == .again { await lookAtMisses(of: queued.card) }

                    applyFreshGather(queue)
                    await advanceToNextCard(notes: notes, notetypes: notetypes, cardRendering: cardRendering)
                } catch {
                    // Do NOT drop the card. Silently removing it from the queue
                    // and advancing meant the review was never recorded, the
                    // card was skipped for the session, remainingCounts drifted
                    // permanently from the backend's, and the user saw an
                    // entirely normal advance.
                    Log.review.error("Answer failed: \(error)")
                    answerError = error.localizedDescription
                }
            }
        }
    }

    public func undo() {
        guard canUndo, !isAdvancing else { return }
        isAdvancing = true

        let collection = self.collection
        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let cardRendering = self.cardRendering
        let answers = undoSteps.reduce(into: [UInt32: CardID]()) { $0[$1.step] = $1.card }

        Task {
            defer { finishTransition() }
            do {
                let (undone, last, queue) = try await Task.detached { () -> (UInt32, UInt32?, QueuedCardsResult) in
                    let undone = try collection.undoLast()
                    let last = try? collection.lastStep()
                    // Re-fetch queue — Anki places the undone card at the front
                    var queue = try scheduler.getQueuedCards(queueFetchLimit)
                    if let card = answers[undone], !queue.cards.contains(where: { $0.card.id == card }) {
                        try scheduler.gatherAnew()
                        queue = try scheduler.getQueuedCards(queueFetchLimit)
                    }
                    return (undone, last, queue)
                }.value

                // The engine undoes the last *collection* operation, which can
                // be a flag or an edit made on this screen. Only an undone
                // answer changes the session's stats.
                let answered = undoSteps.last { $0.step == undone }
                let rating = answered?.rating
                undoSteps.removeAll { $0.step >= undone }
                lastKnownStep = last ?? lastKnownStep
                if let rating {
                    undoneCount += 1
                    missedCard = nil
                    sessionStats.reviewed = max(0, sessionStats.reviewed - 1)
                    sessionStats.totalTimeMs = max(0, sessionStats.totalTimeMs - (answered?.timeMs ?? 0))
                    if rating != .again {
                        sessionStats.correct = max(0, sessionStats.correct - 1)
                    }
                }

                applyFreshGather(queue)
                if rating == nil, let head = queue.cards.first, head.card.id == currentCardId {
                    // An undone flag or edit leaves the same card up, on the
                    // side the user was looking at.
                    currentQueuedCard = head
                    await renderCurrentCardAgain()
                } else {
                    await advanceToNextCard(notes: notes, notetypes: notetypes, cardRendering: cardRendering)
                }
            } catch {
                // Nothing left to undo in the engine, after a sync for example.
                Log.review.error("Undo failed: \(error)")
                undoSteps = []
                requeueError = error.localizedDescription
            }
        }
    }

    // MARK: - Re-queue

    /// A re-queue's claim about what left study, and the cue it warrants.
    /// How that claim is put into words is the study screen's business; this is
    /// only what the session can prove.
    ///
    /// Counted by identity — the ids in the queue snapshot that was thrown away,
    /// minus the ids the deck just handed back — never inferred from the totals.
    /// A card the deck still yields did not leave study, so "Forget Card" claims
    /// nothing. `id` rises with every claim, so a second take-out of the same
    /// size is still a new cue for the caption and its haptic.
    public struct StudyNotice: Equatable, Sendable {
        public let id: Int
        public let cardsTakenOutOfStudyCount: Int
    }

    /// What the session does after a card is taken out of study — suspended,
    /// buried, forgotten, deleted with its note, rescheduled past today: the queue
    /// it was working through is discarded rather than repaired, the remaining
    /// counts are read again, and study continues with whatever the deck yields
    /// next. If nothing is yielded the session is finished, which is the ordinary
    /// finished surface and not an error.
    ///
    /// Re-gathering is not caution, it is the only correct option: any card change
    /// but a flag clears the engine's own study queue, so this snapshot is already
    /// stale by the time the action returns. Splicing our own array instead is the
    /// drift `answer()`'s catch block describes.
    ///
    /// Grades nothing: `sessionStats` is untouched, so a card taken out of study is
    /// never counted as reviewed.
    public func requeueAfterCardRemoval() {
        guard !isAdvancing else {
            // The card menu is not shut during a transition, so a take-out can
            // land mid-answer. The engine already has it; the session's re-read
            // waits its turn rather than being dropped, which is what would
            // leave the counts adrift until the next grade.
            // With no card on screen (start() in flight) nothing was taken out.
            if currentQueuedCard != nil { pendingRequeue = true }
            return
        }
        // Deliberately not a way to start a session: with no card on screen
        // there is nothing to replace. The take-out can still be undone.
        guard currentQueuedCard != nil else {
            guard isFinished else { return }
            isAdvancing = true
            Task {
                defer { finishTransition() }
                await noteChange()
            }
            return
        }
        isAdvancing = true
        // The prefetch is rendering a card that has just left study. A typed-answer
        // diff already checks the card it was computed against before it lands, and
        // the advance below is what flips `showAnswer` off.
        invalidatePrefetch()

        let scheduler = self.scheduler
        let notes = self.notes
        let notetypes = self.notetypes
        let cardRendering = self.cardRendering
        let targetNoteId = currentQueuedCard?.card.nid

        // Identity snapshot of what this action could have touched. A card-menu
        // action aims at the card on screen or at its note, so only that note's
        // queued cards are candidates: a card of another note the fresh gather
        // no longer holds left for some other reason — a sync, another device —
        // and this session does not speak for it.
        let queuedIds = Set(
            cardQueue.filter { $0.card.nid == targetNoteId }.map { $0.card.id }
        )

        Task {
            defer { finishTransition() }
            await noteChange()
            do {
                let queue = try await Task.detached {
                    try scheduler.getQueuedCards(queueFetchLimit)
                }.value

                requeueError = nil
                applyFreshGather(queue)

                let gone = queuedIds.subtracting(queue.cards.map { $0.card.id }).count
                if gone > 0 {
                    studyNoticeSequence += 1
                    studyNotice = StudyNotice(
                        id: studyNoticeSequence,
                        cardsTakenOutOfStudyCount: gone
                    )
                    scheduleStudyNoticeDismiss()
                }

                await advanceToNextCard(notes: notes, notetypes: notetypes, cardRendering: cardRendering)
            } catch {
                // Honest, not silent. The card stays in front of the user, the
                // counts stay where the engine last said they were, and nothing is
                // claimed about a card we never got the chance to re-gather.
                Log.review.error("Re-queue failed: \(error)")
                requeueError = error.localizedDescription
            }
        }
    }

    /// Call after a change made on this screen that is not an answer, so that
    /// Undo can take it back.
    public func noteChange() async {
        let collection = self.collection
        let step = await Task.detached { try? collection.lastStep() }.value
        recordUndoStep(step, rating: nil)
    }

    private func recordUndoStep(_ step: UInt32?, rating: Rating?, timeMs: Int = 0, card: CardID? = nil) {
        guard let step, step > lastKnownStep else { return }
        lastKnownStep = step
        undoSteps.append((step, rating, timeMs, card))
    }

    public func updateAudioPlaying(_ playing: Bool) {
        isAudioPlaying = playing
    }

    public func updateCardChrome(color: Color, isDark: Bool) {
        cardChromeColor = color
        cardChromeIsDark = isDark
    }

    public func bumpReplayRequest() {
        replayRequestID += 1
    }

    public func bumpStopAudioRequest() {
        stopAudioRequestID += 1
    }

    /// Re-renders the current card after the note or template was edited.
    public func refreshAfterEdit() async {
        await noteChange()
        await renderCurrentCardAgain()
    }

    /// The whole engine round-trip runs off the main actor — it used to call
    /// `getNote` and `renderCard` inline, blocking the main thread while the
    /// edit sheet was dismissing.
    private func renderCurrentCardAgain() async {
        guard let queued = currentQueuedCard else { return }
        defer { refreshCount += 1 }
        invalidatePrefetch()   // the edit may have changed a shared notetype

        let notes = self.notes
        let notetypes = self.notetypes
        let cardRendering = self.cardRendering
        let prepared = await Task.detached {
            await prepareCard(
                for: queued,
                notes: notes,
                notetypes: notetypes,
                cardRendering: cardRendering
            )
        }.value

        guard currentQueuedCard?.card.id == queued.card.id else { return }

        currentNote = prepared.note
        renderedFrontHTML = prepared.renderedFrontHTML
        renderedBackHTML = prepared.renderedBackHTML
        cardCSS = prepared.cardCSS
        typedAnswerState = prepared.typedAnswerState
        frontHTML = prepared.frontHTML
        backHTML = strippingTypedAnswerPlaceholders(from: prepared.renderedBackHTML)
        resolvedMode = prepared.resolvedMode
        answerSteps = prepared.answerSteps
        hintsShown = min(hintsShown, hintCount)

        if showAnswer, let state = prepared.typedAnswerState {
            // Re-substitute the back placeholder with the diff; the typed text
            // survives the sheet round-trip in `typedAnswer`.
            let typed = typedAnswer
            let rendered = prepared.renderedBackHTML
            let html = await Task.detached {
                typedAnswerBackHTML(
                    state: state,
                    typedAnswer: typed,
                    renderedBackHTML: rendered,
                    cardRendering: cardRendering
                )
            }.value
            guard currentQueuedCard?.card.id == queued.card.id, showAnswer else { return }
            backHTML = html
        }
    }
}

private extension ReviewSession {
    // MARK: - Private: transitions

    /// Clears the transition gate, then honours a take-out that asked while it
    /// was shut. Nothing may set `isAdvancing = false` on its own: a dropped
    /// re-queue is a session whose counts no longer match the deck's.
    func finishTransition() {
        isAdvancing = false
        if pendingRequeue {
            pendingRequeue = false
            requeueAfterCardRemoval()
        }
    }

    /// Assign a freshly gathered queue and the counts that came with it. Every
    /// path that changes a card goes through here; nothing edits `cardQueue` in
    /// place, because the engine has already thrown its own queue away.
    func applyFreshGather(_ queue: QueuedCardsResult) {
        cardQueue = queue.cards
        remainingCounts = DeckCounts(
            newCount: queue.newCount,
            learnCount: queue.learningCount,
            reviewCount: queue.reviewCount
        )
    }

    /// Only a card that was already learned can be forgotten.
    func lookAtMisses(of card: CardRecord) async {
        guard card.type == 2, MissedCard.isWorthALook(misses: Int(card.lapses) + 1, limit: options.missLimit),
              let note = currentNote, note.id == card.nid,
              let now = try? await cardClient.fetchByNote(card.nid).first(where: { $0.id == card.id }),
              // A preview deck asks without counting.
              now.lapses > card.lapses else { return }
        missedCard = MissedCard(id: card.id, note: note, misses: Int(now.lapses), isPaused: now.queue == -1)
    }

    // MARK: - Private: card advancement

    /// Advances to the next queued card. Pops the queue on the main actor,
    /// then renders the card off the main actor via `Task.detached` and
    /// assigns the resulting state back here. The scheduler/queue mutation
    /// already happened in the caller; this only prepares display state.
    func advanceToNextCard(
        notes: NotesService,
        notetypes: NotetypesService,
        cardRendering: CardRenderingService
    ) async {
        guard let next = cardQueue.first else {
            isFinished = true
            currentQueuedCard = nil
            currentNote = nil
            invalidatePrefetch()
            let decks = self.decks
            outlook = await Task.detached { try? decks.studyOutlook() }.value
            return
        }

        let prepared: PreparedCard
        if let hit = preparedNext, hit.id == next.card.id {
            prepared = hit.card
        } else {
            prepared = await Task.detached {
                await prepareCard(
                    for: next,
                    notes: notes,
                    notetypes: notetypes,
                    cardRendering: cardRendering
                )
            }.value
        }
        preparedNext = nil
        let nextOptions = await studyOptions(for: next.card)

        options = nextOptions
        outlook = nil
        isFinished = false   // an undo can bring a card back after the last one
        currentQueuedCard = next
        currentNote = prepared.note
        resolvedMode = prepared.resolvedMode
        renderedFrontHTML = prepared.renderedFrontHTML
        renderedBackHTML = prepared.renderedBackHTML
        cardCSS = prepared.cardCSS
        typedAnswerState = prepared.typedAnswerState
        typedAnswer = ""
        frontHTML = prepared.frontHTML
        backHTML = prepared.renderedBackHTML  // back substitution happens at reveal
        nextIntervals = next.nextIntervals
        answerSteps = prepared.answerSteps
        hintsShown = 0
        showAnswer = false
        cardShownAt = .now
        answerShownAt = nil
        reviewStartTime = .now
        stopAudioRequestID += 1

        // Spend the user's reading time rendering the card after this one.
        prefetchFollowingCard(
            notes: notes,
            notetypes: notetypes,
            cardRendering: cardRendering
        )
    }

    // MARK: - Prefetch

    /// Renders the card after the current one while the user reads, into a
    /// single-slot cache. Speculative: the queue is re-fetched on every
    /// answer, so a learning card can resurface and change the head — a miss
    /// just costs the work we would have done anyway.
    func prefetchFollowingCard(
        notes: NotesService,
        notetypes: NotetypesService,
        cardRendering: CardRenderingService
    ) {
        prefetchTask?.cancel()
        guard cardQueue.count > 1 else {
            preparedNext = nil
            return
        }
        let next = cardQueue[1]
        guard preparedNext?.id != next.card.id else { return }
        preparedNext = nil

        prefetchTask = Task { [weak self] in
            let prepared = await Task.detached {
                await prepareCard(
                    for: next,
                    notes: notes,
                    notetypes: notetypes,
                    cardRendering: cardRendering
                )
            }.value
            guard !Task.isCancelled else { return }
            _ = await self?.studyOptions(for: next.card)
            guard !Task.isCancelled else { return }
            self?.preparedNext = (id: next.card.id, card: prepared)
        }
    }

    /// Read once per deck and session. A card borrowed by a filtered deck still
    /// follows its home deck.
    func studyOptions(for card: CardRecord) async -> StudyOptions {
        let deck = card.odid == DeckID(0) ? card.did : card.odid
        if let known = optionsByDeck[deck] { return known }
        let decks = self.decks
        let read = await Task.detached { (try? decks.getDeckConfig(deck)).map(StudyOptions.init) }.value
        let options = read ?? StudyOptions()
        optionsByDeck[deck] = options
        return options
    }

    func invalidatePrefetch() {
        prefetchTask?.cancel()
        prefetchTask = nil
        preparedNext = nil
    }

    /// The caption is acknowledgment, not a control: it says what happened and
    /// leaves. Cancelling first is what keeps a second take-out from being cut
    /// short by the first one's dismiss timer.
    func scheduleStudyNoticeDismiss() {
        studyNoticeDismissTask?.cancel()
        studyNoticeDismissTask = Task { [weak self] in
            try? await Task.sleep(for: Self.studyNoticeDisplay)
            guard !Task.isCancelled else { return }
            self?.studyNotice = nil
        }
    }

}

#if DEBUG
extension ReviewSession {
    /// Builds a session with canned display state for SwiftUI previews.
    /// Never calls `start()`, so it touches no backend — `ReviewContent`
    /// previews render the card or finished surface deterministically.
    /// Lives in this file so it can set the `private(set)` display state.
    /// Public because `ReviewContent`'s previews live in the app target.
    public static func preview(
        showAnswer: Bool = false,
        isFinished: Bool = false,
        front: String = "<div class=\"card\">猫</div>",
        back: String = "<div class=\"card\">猫<hr>cat — a small domesticated feline</div>",
        reviewed: Int = 7,
        counts: DeckCounts = DeckCounts(newCount: 5, learnCount: 2, reviewCount: 13)
    ) -> ReviewSession {
        let session = ReviewSession(deckId: DeckID(1))
        session.frontHTML = front
        session.backHTML = back
        session.cardCSS = """
        .card { font-family: -apple-system; font-size: 30px; text-align: center; padding: 24px; }
        hr { margin: 20px 0; border: none; border-top: 1px solid #ccc; }
        """
        session.showAnswer = showAnswer
        session.isFinished = isFinished
        session.sessionStats = SessionStats(reviewed: reviewed, correct: 6, totalTimeMs: 42_000)
        session.remainingCounts = counts
        session.deckName = "한국어 · Vocab Typing"
        session.nextIntervals = [.again: "<1m", .hard: "8m", .good: "1d", .easy: "4d"]
        session.undoSteps = reviewed > 0 ? [(1, .good, 6000, nil)] : []
        return session
    }
}
#endif
