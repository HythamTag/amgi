//
//  ReviewCardArea.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 20.08.2026.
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
import Handwriting
import TemplatesFeature
import Sharing
import ReviewCore
import SwiftUINavigation
import UIKit

// MARK: - Card Area

/// The card region of the reviewer: the flip surface and the reveal/rating
/// controls. Extracted from `ReviewContent` so that session
/// mutations it doesn't read (audio-playing toggles, toast, deck counts) skip
/// its body — otherwise every such change re-runs `CardWebView.updateUIView`
/// and its regex HTML processing. Owns the native
/// audio player, which is only relevant here.
struct ReviewCardArea: View {
    let session: ReviewSession
    let cardContentAlignment: String
    let tapLookup: Bool
    let showNextReviewTime: Bool
    let lookupHighlight: LookupHighlight
    let shortcutsEnabled: Bool
    let ink: InkModel
    @Binding var lookupQuery: String?

    @Environment(\.palette) private var palette
    @Shared(.appStorage(ReaderPreferences.Keys.dictionaryScanLength))
    private var dictionaryScanLength: Int = 16
    @State private var nativeAudioPlayer = NativeCardAudioPlayer()
    @State private var controlsHeight: CGFloat = 0
    @State private var isWide = true

    private var mediaFolder: URL? { session.mediaFolder }

    var body: some View {
        if session.currentCardId == nil {
            // No card prepared yet — `start()` is still in its backend round
            // trip. Rendering the normal chrome here meant an empty WKWebView
            // under a "HTML · sandboxed" label and a dead Show Answer button,
            // with nothing to say the app was working.
            preparingCard
        } else {
            cardContent
        }
    }

    private var preparingCard: some View {
        VStack(spacing: AmgiSpacing.md) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            Text("Preparing cards\u{2026}", bundle: .module)
                .amgiFont(.body)
                .foregroundStyle(palette.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var cardContent: some View {
        // The card stays the first child in both layouts, so opening the page
        // never rebuilds the web view.
        let layout = isWide
            ? AnyLayout(HStackLayout(spacing: AmgiSpacing.lg))
            : AnyLayout(VStackLayout(spacing: AmgiSpacing.lg))
        return layout {
            cardRegion
            if ink.placement == .page {
                InkPagePanel(ink: ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .deskSheet(palette.surface)
            }
        }
        .overlay(alignment: .bottom) {
            if ink.showsPens { InkBar(ink: ink).transition(AmgiMotion.slide(from: .bottom)) }
        }
        .animation(AmgiMotion.standard, value: ink.showsPens)
        .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
        .animation(AmgiMotion.quick, value: session.showAnswer)
        .onChange(of: inkPosition, initial: true) { _, position in ink.move(to: position, rating: session.tappedRating) }
    }

    private var inkPosition: InkNotebook.Position {
        InkNotebook.Position(
            cardId: session.currentCardId,
            reviewed: session.sessionStats.reviewed,
            undone: session.undoneCount
        )
    }

    /// Ink follows the card's own background, which can differ from the app's.
    private var cardInkState: InkCanvasState {
        let style: UIUserInterfaceStyle = session.cardChromeColor == .clear
            ? .unspecified
            : (session.cardChromeIsDark ? .dark : .light)
        return ink.canvasState(for: .card, style: style)
    }

    /// The card has its own colour; the desk around it is that of the app.
    private var paper: Color {
        session.cardChromeColor == .clear ? palette.surfaceElevated : session.cardChromeColor
    }

    private var cardRegion: some View {
        cardFlipRegion
            .onChange(of: session.stopAudioRequestID) { _, _ in
                if isNativeMode { nativeAudioPlayer.stop() }
            }
            .onChange(of: session.currentCardId, initial: true) { _, _ in
                if session.options.playsAudioAutomatically { playNativeAudio() }
            }
            .onChange(of: session.showAnswer) { _, shown in
                if shown, session.options.playsAudioAutomatically { playNativeAudio(skipsQuestion: true) }
            }
            .onChange(of: session.replayRequestID) { _, _ in
                playNativeAudio(skipsQuestion: !session.options.replaysQuestionWithAnswer)
            }
            .onChange(of: nativeAudioPlayer.isPlaying) { _, playing in
                if isNativeMode { session.updateAudioPlaying(playing) }
            }
            .onDisappear { nativeAudioPlayer.stop() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A native card draws its own sheet.
            .deskSheet(paper, isShown: !isNativeMode)
            // The answers lie below the card, not on it.
            .padding(.bottom, controlsHeight)
            .overlay(alignment: .bottom) {
                controls
                    // The pens lie below them.
                    .padding(.bottom, ink.showsPens ? WritingTools.barHeight - AmgiSpacing.xl : 0)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                        controlsHeight = height
                    }
            }
    }

    private var controls: some View {
        VStack(spacing: AmgiSpacing.sm) {
            if session.isTypedAnswerCard {
                TypedAnswerField(session: session)
            }
            if session.hintsShown > 0, !session.showAnswer { HintPanel(session: session) }

            if session.showAnswer {
                answerButtons
            } else {
                HStack(spacing: AmgiSpacing.sm) {
                    if session.hintCount > 0, session.hintsShown == 0 { hintButton }
                    Button {
                        session.revealAnswer()
                    } label: {
                        Text("Show Answer", bundle: .module)
                            .amgiFont(.bodyEmphasis)
                            .frame(maxWidth: .infinity, minHeight: ReviewControl.labelHeight)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accentFill)
                    .buttonBorderShape(.roundedRectangle(radius: AmgiRadius.control))
                    .keyboardShortcut(keyboardActive ? KeyboardShortcut(.space, modifiers: []) : nil)
                }
            }
        }
        .frame(maxWidth: ReviewControl.maxWidth)
        .padding(.vertical, AmgiSpacing.md)
    }

    private var hintButton: some View {
        Button { session.showHint() } label: {
            Text("Hint", bundle: .module)
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, AmgiSpacing.sm)
                .frame(minHeight: ReviewControl.labelHeight)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: AmgiRadius.control))
        .background(palette.surface, in: RoundedRectangle(cornerRadius: AmgiRadius.control, style: .continuous))
        .keyboardShortcut(keyboardActive ? KeyboardShortcut("h", modifiers: []) : nil)
        .accessibilityIdentifier("review.hint")
    }

    /// Question, writing and answer share one page that scrolls. Only the web
    /// view can lay that out, so it draws every card that is written on.
    private var renderMode: ResolvedRenderMode {
        ink.placement == .card ? .html : session.resolvedMode
    }

    private var isNativeMode: Bool {
        if case .native = renderMode { return true }
        return false
    }

    private var keyboardActive: Bool {
        shortcutsEnabled && !session.isTypedAnswerCard
    }

    /// The reveal region. Native cards get the 3D flip (pure SwiftUI, crisp);
    /// WebView cards swap sides without rotation, because 3D-rotating a live
    /// `WKWebView` rasterizes to a blurred frame mid-flip.
    @ViewBuilder
    private var cardFlipRegion: some View {
        if isNativeMode {
            FlipContainer(showBack: session.showAnswer) { isBack in
                cardSurface(isBack: isBack)
            }
        } else {
            cardSurface(isBack: session.showAnswer)
        }
    }

    @ViewBuilder
    private func cardSurface(isBack: Bool) -> some View {
        switch renderMode {
        case .native(let front, let back):
            NativeCardView(
                content: isBack ? back : front,
                isAnswerSide: isBack,
                mediaFolder: mediaFolder
            )
        case .html:
            VStack(spacing: 0) {
                CardWebView(
                    html: isBack ? session.backHTML : session.frontHTML,
                    cardCSS: session.cardCSS,
                    autoplayEnabled: session.options.playsAudioAutomatically,
                    isAnswerSide: isBack,
                    cardOrdinal: session.currentCardOrdinal,
                    replayRequestID: session.replayRequestID,
                    stopAudioRequestID: session.stopAudioRequestID,
                    replayMode: !isBack ? .question
                        : session.options.replaysQuestionWithAnswer ? .answerWithQuestion : .answerOnly,
                    lookupPopupEnabled: tapLookup && !session.requiresTypedAnswerInput,
                    dictionaryScanLength: dictionaryScanLength,
                    lookupHighlight: lookupHighlight,
                    // A centered question moves up when its answer appears;
                    // the ink written around it would stay behind.
                    contentAlignment: ink.placement == .card
                        ? .top
                        : CardWebViewContentAlignment(rawValue: cardContentAlignment) ?? .center,
                    ink: ink,
                    inkState: cardInkState,
                    onAudioStateChange: { playing in session.updateAudioPlaying(playing) },
                    onCardBackgroundColorChange: { color, isDark in
                        session.updateCardChrome(color: color, isDark: isDark)
                    },
                    // No tap-lookup while the typed-answer input is up — the
                    // dictionary would hand over the answer to be typed.
                    onLookupRequested: tapLookup && !session.requiresTypedAnswerInput ? { text, _, _ in
                        if let text, !text.isEmpty { lookupQuery = text }
                    } : nil,
                    onShowAnswerRequested: { session.revealAnswer() }
                )
            }
        }
    }

    /// - Parameter skipsQuestion: leaves out what the answer only repeats from
    ///   the question above its `<hr id=answer>`.
    private func playNativeAudio(skipsQuestion: Bool = false) {
        guard case .native(let front, let back) = renderMode else { return }
        var files = session.showAnswer ? back.audioFiles : front.audioFiles
        if skipsQuestion, session.showAnswer, files.starts(with: front.audioFiles),
           session.backHTML.contains(/id=["']?answer/) {
            files.removeFirst(front.audioFiles.count)
        }
        guard !files.isEmpty else { return }
        nativeAudioPlayer.play(files: files, mediaFolder: mediaFolder)
    }

    private var answerButtons: some View {
        RatingBar(
            intervals: session.nextIntervals,
            showIntervals: showNextReviewTime,
            isDisabled: session.isAdvancing,
            shortcutsEnabled: keyboardActive,
            offersEasy: session.hintsShown == 0,
            onRate: { rating in session.answer(rating: rating) }
        )
    }
}

/// Native input for typed-answer (`{{type:}}`) cards. Native rather than an
/// in-card HTML input because WKWebView ignores web keyboard attributes and
/// the predictive bar would offer the answer as a suggestion.
struct TypedAnswerField: View {
    @Bindable var session: ReviewSession
    @FocusState private var focused: Bool

    var body: some View {
        TextField(L("Type the answer"), text: text)
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .submitLabel(.done)
            .onSubmit { session.revealAnswer() }
            .focused($focused)
            .onAppear { focused = true }
    }

    private var text: Binding<String> {
        Binding(
            get: { session.typedAnswer },
            set: { if !session.showAnswer { session.typedAnswer = $0 } }
        )
    }
}
