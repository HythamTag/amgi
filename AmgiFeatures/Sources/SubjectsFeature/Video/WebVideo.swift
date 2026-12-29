//
//  WebVideo.swift
//  SubjectsFeature
//

import Foundation
import SwiftUI
import Theme
import UIKit
import WebKit

/// Plays a video of the internet in the player of its own page. Nothing is
/// copied, and nothing lies in front of it.
@MainActor
final class WebVideo: NSObject {
    /// What the player says twice a second.
    struct Moment {
        let time: Double
        /// Zero while it is not known, and for something live.
        let length: Double
        let isPlaying: Bool
    }

    enum Problem {
        /// Taken away, or private.
        case gone
        /// Its owner wants it to be watched there.
        case onlyThere
        case noInternet
        case other

        var text: String {
            switch self {
            case .gone: L("This video is private, or it was taken away.")
            case .onlyThere: L("Its owner allows it only on its own page.")
            case .noInternet: L("A link needs the internet. Videos from your files play without it.")
            case .other: L("This page doesn't play here.")
            }
        }
    }

    let view: WKWebView
    var onMoment: ((Moment) -> Void)?
    var onProblem: ((Problem) -> Void)?
    var onName: ((String) -> Void)?

    private let site: VideoSite
    private var start: Double
    /// The part of the page where the video is.
    private var frame: WKFrameInfo?
    private var hasBegun = false

    /// YouTube wants to know who shows its video.
    private static let own = URL(string: "https://com.amgiapp.amgiapp")
    private static let name = "video"
    /// Our words don't meet those of the page.
    private static let world = WKContentWorld.world(name: "amgi.video")

    init(_ site: VideoSite, at start: Double) {
        self.site = site
        self.start = start
        let settings = WKWebViewConfiguration()
        settings.allowsInlineMediaPlayback = true
        settings.preferences.isElementFullscreenEnabled = true
        // Only a page of ours may begin when the app says so.
        settings.mediaTypesRequiringUserActionForPlayback = site.isYouTube ? [] : .all
        view = WKWebView(frame: .zero, configuration: settings)
        super.init()
        let content = settings.userContentController
        content.add(self, contentWorld: site.isYouTube ? .page : Self.world, name: Self.name)
        if !site.isYouTube { content.addUserScript(WKUserScript(source: Self.watcher, injectionTime: .atDocumentEnd, forMainFrameOnly: false, in: Self.world)) }
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.navigationDelegate = self
        view.uiDelegate = self
        load()
    }

    func load() {
        hasBegun = false
        frame = nil
        switch site {
        case .youTube(let id): view.loadHTMLString(Self.player(id, at: start), baseURL: Self.own)
        case .page(let url): view.load(URLRequest(url: url))
        case .film: break
        }
    }

    func seek(to time: Double) {
        start = time
        run("amgi.seek(time)", ["time": time])
    }

    func pause() { run("amgi.pause()") }

    /// The page holds on to it until then.
    func close() {
        onMoment = nil
        onProblem = nil
        onName = nil
        pause()
        view.stopLoading()
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        view.loadHTMLString("", baseURL: nil)
        view.removeFromSuperview()
    }

    private func run(_ words: String, _ values: [String: Any] = [:]) {
        view.callAsyncJavaScript("if (globalThis.amgi) " + words, arguments: values, in: frame, in: site.isYouTube ? .page : Self.world)
    }

    // MARK: The two pages

    private static let tell = "webkit.messageHandlers.video.postMessage"

    /// YouTube's own player and nothing else.
    private static func player(_ id: String, at start: Double) -> String {
        """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html, body, #player { margin: 0; width: 100%; height: 100%; background: #000; overflow: hidden }</style></head>
        <body><div id="player"></div><script>
        var player;
        function moment() {
            if (!player || !player.getPlayerState) return;
            \(tell)({ time: player.getCurrentTime() || 0, length: player.getDuration() || 0, isPlaying: player.getPlayerState() === 1 });
        }
        var amgi = { seek: function (time) { player.seekTo(time, true) }, pause: function () { player.pauseVideo() } };
        function onYouTubeIframeAPIReady() {
            player = new YT.Player("player", {
                host: "https://www.youtube-nocookie.com", width: "100%", height: "100%", videoId: "\(id)",
                playerVars: { playsinline: 1, rel: 0, start: \(Int(start)), origin: location.origin },
                events: { onStateChange: moment, onError: function (problem) { \(tell)({ problem: problem.data }) } }
            });
            setInterval(moment, 500);
        }
        </script><script src="https://www.youtube.com/iframe_api" onerror="\(tell)({ problem: 0 })"></script></body></html>
        """
    }

    /// Looks at the largest video of any other page.
    private static let watcher = """
        (function () {
            function video() {
                return Array.from(document.querySelectorAll("video")).filter(function (one) { return one.duration > 0 })
                    .sort(function (one, other) { return other.clientWidth * other.clientHeight - one.clientWidth * one.clientHeight })[0];
            }
            globalThis.amgi = {
                seek: function (time) { var one = video(); if (one) one.currentTime = time },
                pause: function () { var one = video(); if (one) one.pause() }
            };
            setInterval(function () {
                var one = video();
                if (one) \(tell)({ time: one.currentTime, length: isFinite(one.duration) ? one.duration : 0, isPlaying: !one.paused && !one.ended });
            }, 500);
        })();
        """
}

private extension VideoSite {
    var isYouTube: Bool { if case .youTube = self { true } else { false } }
}

// MARK: What the page says

extension WebVideo: WKScriptMessageHandler {
    func userContentController(_ content: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let values = message.body as? [String: Any] else { return }
        if let problem = values["problem"] as? Double {
            // 100 is gone, 101 and 150 may not be shown elsewhere.
            onProblem?(problem == 0 ? .noInternet : problem == 100 ? .gone : [101, 150].contains(problem) ? .onlyThere : .other)
            return
        }
        guard let time = values["time"] as? Double, let length = values["length"] as? Double, let isPlaying = values["isPlaying"] as? Bool else { return }
        if !site.isYouTube, frame == nil {
            frame = message.frameInfo
            if start > 0 { seek(to: start) }
        }
        // Before it runs it says zero, wherever it is going to begin.
        hasBegun = hasBegun || isPlaying
        if hasBegun { onMoment?(Moment(time: time, length: length, isPlaying: isPlaying)) }
    }
}

extension WebVideo: WKNavigationDelegate, WKUIDelegate {
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url, ["https", "about", "blob", "data"].contains(url.scheme?.lowercased() ?? "") else { return .cancel }
        // The name of a video leads to YouTube. That opens outside.
        if site.isYouTube, action.targetFrame?.isMainFrame != false, url.scheme == "https", url.host() != Self.own?.host() {
            await UIApplication.shared.open(url)
            return .cancel
        }
        return .allow
    }

    /// Something that wants a window of its own.
    func webView(
        _ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = action.request.url, url.scheme == "https" else { return nil }
        if site.isYouTube { UIApplication.shared.open(url) } else { view.load(action.request) }
        return nil
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        if !site.isYouTube, let name = view.title, !name.isEmpty { onName?(name) }
    }

    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        let code = (error as? URLError)?.code
        // One page took the place of another.
        guard code != .cancelled, (error as NSError).domain == NSURLErrorDomain else { return }
        onProblem?(code == .notConnectedToInternet || code == .networkConnectionLost || code == .timedOut ? .noInternet : .other)
    }

    /// The iPad needed its room.
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { load() }
}

/// Holds the page of a video. The page stays when the window becomes a panel.
struct WebVideoView: UIViewRepresentable {
    let video: WebVideo

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let page = video.view
        guard page.superview !== view else { return }
        view.subviews.forEach { $0.removeFromSuperview() }
        page.frame = view.bounds
        page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(page)
    }
}
