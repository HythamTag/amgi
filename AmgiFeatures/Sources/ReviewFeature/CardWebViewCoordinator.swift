//
//  CardWebViewCoordinator.swift
//  ReviewFeature
//
//  Created by Vladimir Gusev on 01.05.2026.
//

import OSLog
import AppCore
import Foundation
import WebKit
import SwiftUI
import AVFoundation
import UIKit
import SafariServices
import AmgiCardWeb

private final class TTSUtterance: AVSpeechUtterance {
    var token = 0
}

// MARK: - CardWebViewCoordinator

/// WKNavigationDelegate + WKScriptMessageHandler + AVSpeechSynthesizerDelegate
/// for CardWebView.  Lifted from the DreamAfar fork (AnkiApp/Sources/Review/CardWebView.swift
/// — nested `Coordinator` class, lines ~1757-2053) and promoted to a top-level type.
///
/// The coordinator is responsible for:
///  - Receiving the 7 JS bridge messages (amgi* names)
///  - Calling back to the SwiftUI layer via stored closures
///  - AVSpeechSynthesizer integration for TTS
///  - Frame-load lifecycle so per-card evaluateJavaScript runs at the right moment
@MainActor
final class CardWebViewCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, AVSpeechSynthesizerDelegate {

    // MARK: State tracked across updates

    var lastPageSignature: String?
    var lastContentSignature: String?
    var lastReplayRequestID: Int = 0
    var lastStopAudioRequestID: Int = 0
    var lastLookupHighlightGeneration: Int = 0
    var isPageLoaded = false
    /// For the log: how long someone waits for the first card.
    private var opened: ContinuousClock.Instant? = .now
    var pendingUpdateScript: String?
    /// What is on screen, to show it again when its process has ended.
    var frameHTML: String?
    var cardScript: String?
    /// A link was followed inside the card, so the card's own page is gone.
    private(set) var showsLinkedPage = false
    var bodyPaddingBottom = 16
    var paddingScript: String { "amgiSetBodyPaddingBottom(\(bodyPaddingBottom));" }
    weak var currentWebView: WKWebView?
    private(set) var inkLayer: InkWebLayer?
    private var paperInkBottom = 0
    var paperScript: String { "window.amgiSetInkBottom && window.amgiSetInkBottom(\(paperInkBottom));" }
    /// Where the writing ended when the answer was opened. It stays the same
    /// while the answer is up, so the text never moves under the pencil.
    private var answerInkBottom: Int?

    // MARK: Callbacks (injected by makeCoordinator)

    private let onAudioStateChange: ((Bool) -> Void)?
    private let onCardBackgroundColorChange: ((Color, Bool) -> Void)?
    /// Comes and goes: a dictionary can turn up after the first card.
    var onLookupRequested: ((String?, String?, CGPoint) -> Void)?
    /// A card is on the screen, or it never will be.
    var onShown: (() -> Void)?
    var onPreviewAction: (@MainActor @Sendable (String, String) -> Void)?
    private let onShowAnswerRequested: (() -> Void)?

    // MARK: Private state

    private var lastThemePayload: String?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var activeUtterance: TTSUtterance?
    private var ttsRequestID: String?
    private var lastTTSToken = 0

    // MARK: Init

    init(
        onAudioStateChange: ((Bool) -> Void)? = nil,
        onCardBackgroundColorChange: ((Color, Bool) -> Void)? = nil,
        onLookupRequested: ((String?, String?, CGPoint) -> Void)? = nil,
        onShowAnswerRequested: (() -> Void)? = nil
    ) {
        self.onAudioStateChange = onAudioStateChange
        self.onCardBackgroundColorChange = onCardBackgroundColorChange
        self.onLookupRequested = onLookupRequested
        self.onShowAnswerRequested = onShowAnswerRequested
        super.init()
        speechSynthesizer.delegate = self
    }

    // MARK: - Ink

    /// The layer is built the first time writing is switched on, so a card
    /// nobody writes on keeps the plain web view.
    func updateInk(_ ink: InkModel?, state: InkCanvasState?, in webView: WKWebView) {
        guard let ink, let state else { return }
        if inkLayer == nil {
            guard state.isVisible else { return }
            let layer = InkWebLayer(ink: ink, scrollView: webView.scrollView)
            layer.onFingerTap = { [weak self, weak webView] point in
                guard let webView else { return }
                self?.forwardTap(at: point, in: webView)
            }
            layer.onPaperChange = { [weak self, weak webView] bottom in
                self?.sizePaper(below: bottom, in: webView)
            }
            inkLayer = layer
        }
        inkLayer?.apply(state)
    }

    private func sizePaper(below bottom: CGFloat, in webView: WKWebView?) {
        paperInkBottom = Int(bottom.rounded(.up))
        guard isPageLoaded else { return }
        webView?.evaluateJavaScript(paperScript) { _, error in
            if let error { Log.review.error("Paper size update failed: \(error)") }
        }
    }

    /// The place below which the answer may start, `0` for no writing.
    func inkBottom(isAnswerSide: Bool) -> Int {
        guard isAnswerSide, let inkLayer, inkLayer.isVisible else {
            answerInkBottom = nil
            return 0
        }
        let bottom = answerInkBottom ?? Int(inkLayer.inkBottom.rounded(.up))
        answerInkBottom = bottom
        return bottom
    }

    /// The ink layer covers the card, so a finger's tap reaches the page only
    /// through here. Links are resolved natively: the page's own link handler
    /// rejects scripted clicks, which keeps a card from opening links itself.
    private func forwardTap(at point: CGPoint, in webView: WKWebView) {
        Task { [weak self, weak webView] in
            let result = try? await webView?.callAsyncJavaScript(
                Self.forwardTapScript,
                arguments: ["px": Double(point.x), "py": Double(point.y)],
                contentWorld: Self.linkWorld
            )
            if let href = result as? String { self?.openLink(href) }
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "amgiPreviewAction" {
            guard message.frameInfo.isMainFrame, let info = message.body as? [String: String],
                  let id = info["id"], let action = info["action"] else { return }
            onPreviewAction?(id, action)
            return
        }
        if message.name == "amgiShowAnswer" {
            onShowAnswerRequested?()
            return
        }

        if message.name == "amgiAudioState" {
            if let isPlaying = message.body as? Bool {
                onAudioStateChange?(isPlaying)
            } else if let number = message.body as? NSNumber {
                onAudioStateChange?(number.boolValue)
            }
            return
        }

        if message.name == "amgiStopTts" {
            stopTTS()
            return
        }

        if message.name == "amgiSpeakTts" {
            speakTTS(from: message.body)
            return
        }


        if message.name == "amgiCardTheme" {
            guard let body = message.body as? [String: Any] else { return }
            let colorString = body["backgroundColor"] as? String ?? ""
            let isDark = (body["isDark"] as? Bool) ?? false
            let payload = colorString + "|" + String(isDark)
            guard payload != lastThemePayload else { return }
            lastThemePayload = payload
            guard let color = Self.parseCSSColor(colorString) else { return }
            onCardBackgroundColorChange?(color, isDark)
            return
        }

        if message.name == "amgiLookupText" {
            // Silently drop when no lookup callback is wired (inert behavior per Q1 resolution).
            guard let body = message.body as? [String: Any] else { return }
            let text = body["text"] as? String
            let sentence = body["sentence"] as? String
            let x = (body["x"] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
            let y = (body["y"] as? NSNumber).map { CGFloat(truncating: $0) } ?? 0
            onLookupRequested?(text, sentence, CGPoint(x: x, y: y))
            return
        }

        guard message.name == "amgiOpenLink" else { return }
        let href: String?
        if let string = message.body as? String {
            href = string
        } else {
            href = nil
        }

        guard let href, !href.isEmpty else { return }
        openLink(href)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        guard let token = (utterance as? TTSUtterance)?.token else { return }
        Task { @MainActor [weak self] in
            guard let self, self.activeUtterance?.token == token else { return }
            self.onAudioStateChange?(true)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard let token = (utterance as? TTSUtterance)?.token else { return }
        Task { @MainActor [weak self] in
            self?.finishTTS(token)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        guard let token = (utterance as? TTSUtterance)?.token else { return }
        Task { @MainActor [weak self] in
            self?.finishTTS(token)
        }
    }

    // MARK: - TTS

    func stopTTS() {
        let hadUtterance = activeUtterance != nil
        activeUtterance = nil
        ttsRequestID = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
        if hadUtterance { onAudioStateChange?(false) }
    }

    private func finishTTS(_ token: Int) {
        guard activeUtterance?.token == token else { return }
        activeUtterance = nil
        let requestID = ttsRequestID
        ttsRequestID = nil
        // A JS-driven request ends the state itself: it sends true for the next queue item or false after the last.
        guard requestID != nil else {
            onAudioStateChange?(false)
            return
        }
        echoTTSFinished(requestID)
    }

    private func echoTTSFinished(_ requestID: String?) {
        guard let requestID else { return }
        // The page may have been replaced; if nothing handled the id and nothing else is playing, JS will never end the audio state.
        guard let webView = currentWebView,
              let data = try? JSONSerialization.data(withJSONObject: [requestID]),
              let argument = String(data: data, encoding: .utf8) else {
            onAudioStateChange?(false)
            return
        }
        webView.evaluateJavaScript("(window.amgiTtsFinished?.(\(argument)[0]) === true) || window.__amgiAudioPlaying === true") { [weak self] result, _ in
            if result as? Bool != true { self?.onAudioStateChange?(false) }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        // Cards render untrusted, shared-deck-authored HTML and JS, so the
        // only navigations allowed are the app's own asset scheme and the
        // about: document itself. `file:` and `javascript:` were whitelisted
        // here, which removed the app's own guard against a card navigating
        // the frame to a local file or injecting script through a URL.
        let scheme = url.scheme?.lowercased()
        if scheme == "about" || scheme == CardAssetPath.scheme {
            decisionHandler(.allow)
            return
        }
        if url.isFileURL || scheme == "javascript" {
            Log.review.error("Blocked \(scheme ?? "unknown", privacy: .public) navigation from card content")
            decisionHandler(.cancel)
            return
        }

        let isWebLink = scheme == "http" || scheme == "https"
        guard isWebLink else {
            Log.review.error("Blocked script-initiated \(scheme ?? "unknown", privacy: .public) navigation from card content")
            decisionHandler(.cancel)
            return
        }
        // Not in here, where it would take the place of the card.
        decisionHandler(.cancel)
        DispatchQueue.main.async { self.openExternally(url) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        showsLinkedPage = ["http", "https"].contains(webView.url?.scheme?.lowercased())
        isPageLoaded = !showsLinkedPage
        guard isPageLoaded else { return }

        guard let pendingUpdateScript else { return }
        self.pendingUpdateScript = nil
        let loaded = ContinuousClock.now
        webView.evaluateJavaScript(paperScript + paddingScript + pendingUpdateScript) { [weak self] _, error in
            if let error {
                Log.review.error("evaluateJavaScript error: \(error)")
            }
            guard let self else { return }
            onShown?()
            guard let start = opened else { return }
            opened = nil
            let page = loaded - start, card = ContinuousClock.now - start
            Log.review.notice("First card: page after \(page, privacy: .public), card after \(card, privacy: .public)")
        }
    }

    /// iPadOS can end the page's process while the app is in the background.
    /// Without this the card would stay blank.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard let frameHTML else { return }
        isPageLoaded = false
        pendingUpdateScript = cardScript
        webView.loadHTMLString(frameHTML, baseURL: CardAssetPath.cardBaseURL)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        Log.review.error("Navigation failed: \(error)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        Log.review.error("Provisional navigation failed: \(error)")
    }

}

extension CardWebViewCoordinator {
    /// Returns the link under the tap, or clicks the element there.
    static let forwardTapScript = """
        const x = px - window.scrollX, y = py - window.scrollY;
        const target = document.elementFromPoint(x, y);
        if (!target) return null;
        const anchor = target.closest('a[href]');
        const href = anchor ? anchor.getAttribute('href') : null;
        if (href && !href.startsWith('#') && !href.startsWith('javascript:')) return anchor.href || href;
        target.dispatchEvent(new MouseEvent('click', {
            bubbles: true, cancelable: true, view: window, clientX: x, clientY: y
        }));
        return null;
        """

    static let linkWorld = WKContentWorld.world(name: "amgiLinks")

    static let linkTapScript = """
        document.addEventListener('click', function(event) {
            if (!event.isTrusted) return;
            const button = event.target.closest?.('#qa > article[data-turn] > footer > button[data-action]');
            const action = window.webkit.messageHandlers.amgiPreviewAction;
            if (button && action) {
                event.preventDefault();
                action.postMessage({id: button.closest('article').dataset.turn, action: button.dataset.action});
                return;
            }
            var anchor = event.target && event.target.closest ? event.target.closest('a[href]') : null;
            if (!anchor) return;
            var href = anchor.getAttribute('href');
            if (!href || href.startsWith('#') || href.startsWith('javascript:')) return;
            event.preventDefault();
            window.webkit.messageHandlers.amgiOpenLink.postMessage(anchor.href || href);
        }, true);
        """
}

private extension CardWebViewCoordinator {
    func speakTTS(from body: Any) {
        guard let payload = body as? [String: Any] else { return }
        let requestID = payload["requestID"] as? String
        let text = (payload["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else {
            echoTTSFinished(requestID)
            return
        }

        stopTTS()

        let utterance = TTSUtterance(string: text)
        lastTTSToken += 1
        utterance.token = lastTTSToken
        let lang = ((payload["lang"] as? String) ?? "").replacingOccurrences(of: "_", with: "-")
        let preferredVoices = ((payload["voices"] as? String) ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let voice = preferredVoice(lang: lang, preferredNames: preferredVoices) {
            utterance.voice = voice
        } else if !lang.isEmpty {
            utterance.voice = AVSpeechSynthesisVoice(language: lang)
        }

        let speedMultiplier = Float((payload["speed"] as? String) ?? "") ?? 1
        let mappedRate = AVSpeechUtteranceDefaultSpeechRate * max(0.25, min(speedMultiplier, 2.0))
        utterance.rate = min(max(mappedRate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        activeUtterance = utterance
        ttsRequestID = requestID
        speechSynthesizer.speak(utterance)
    }

    func preferredVoice(lang: String, preferredNames: [String]) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()

        for preferredName in preferredNames {
            if let voice = voices.first(where: { $0.identifier.caseInsensitiveCompare(preferredName) == .orderedSame }) {
                return voice
            }
            if let voice = voices.first(where: { $0.name.caseInsensitiveCompare(preferredName) == .orderedSame }) {
                return voice
            }
        }

        guard !lang.isEmpty else { return nil }
        return voices.first(where: { $0.language.caseInsensitiveCompare(lang) == .orderedSame })
            ?? voices.first(where: { $0.language.lowercased().hasPrefix(lang.lowercased()) })
    }

    // MARK: - Link handling

    func openLink(_ href: String) {
        let resolvedURL = URL(string: href, relativeTo: currentWebView?.url)?.absoluteURL
            ?? URL(string: href)

        guard let url = resolvedURL else { return }

        DispatchQueue.main.async { self.openExternally(url) }
    }

    func openExternally(_ url: URL) {
        if url.scheme == "http" || url.scheme == "https" {
            presentSafariView(url: url)
        } else {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    func presentSafariView(url: URL) {
        // `.first` could pick a background scene and `windows.first` is not
        // necessarily the key window, so under multi-window or Stage Manager
        // a tapped card link could present on the wrong window — or nowhere.
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.keyWindow?.rootViewController else {
            UIApplication.shared.open(url)
            return
        }
        var topVC = root
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        let safari = SFSafariViewController(url: url)
        topVC.present(safari, animated: true)
    }

    // MARK: - CSS color parsing

    static func parseCSSColor(_ cssColor: String) -> Color? {
        let trimmed = cssColor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("#") {
            return parseHexColor(trimmed)
        }

        if trimmed.hasPrefix("rgb(") || trimmed.hasPrefix("rgba(") {
            let pattern = #"rgba?\((\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?\)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            let range = NSRange(location: 0, length: trimmed.utf16.count)
            guard let match = regex.firstMatch(in: trimmed, options: [], range: range) else { return nil }

            func component(_ idx: Int) -> Double {
                guard let r = Range(match.range(at: idx), in: trimmed) else { return 0 }
                let value = Double(trimmed[r]) ?? 0
                return max(0, min(255, value)) / 255.0
            }

            var alpha: Double = 1
            if match.range(at: 4).location != NSNotFound,
               let r = Range(match.range(at: 4), in: trimmed) {
                let value = Double(trimmed[r]) ?? 1
                alpha = max(0, min(1, value))
            }

            return Color(red: component(1), green: component(2), blue: component(3), opacity: alpha)
        }

        if trimmed == "transparent" {
            return .clear
        }

        return nil
    }

    static func parseHexColor(_ hex: String) -> Color? {
        let value = String(hex.dropFirst())
        let chars = Array(value)
        func hexByte(_ a: Character, _ b: Character) -> UInt8 {
            UInt8(String([a, b]), radix: 16) ?? 0
        }

        switch chars.count {
        case 3:
            let r = hexByte(chars[0], chars[0])
            let g = hexByte(chars[1], chars[1])
            let b = hexByte(chars[2], chars[2])
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        case 6:
            let r = hexByte(chars[0], chars[1])
            let g = hexByte(chars[2], chars[3])
            let b = hexByte(chars[4], chars[5])
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        case 8:
            let r = hexByte(chars[0], chars[1])
            let g = hexByte(chars[2], chars[3])
            let b = hexByte(chars[4], chars[5])
            let a = hexByte(chars[6], chars[7])
            return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
        default:
            return nil
        }
    }
}
