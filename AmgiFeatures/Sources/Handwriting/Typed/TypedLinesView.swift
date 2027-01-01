//
//  TypedLinesView.swift
//  Handwriting
//

import AmgiCardWeb
import AppCore
import AppShared
import Foundation
import OSLog
package import SwiftUI
import Theme
package import WebKit

/// Where someone touched the typed lines.
package struct TouchedSign: Equatable, Identifiable, Sendable {
    package var line: Int
    /// In the signs of that line, or `nil` between them.
    package var sign: Int?
    /// On the view.
    package var rect: CGRect

    package var id: String { "\(line) \(sign ?? -1)" }
}

/// Shows what was read. Signs that need a look are marked.
package struct TypedLinesView: UIViewRepresentable {
    package struct Look: Equatable {
        package var letters: Letters
        package var size: CGFloat
        package var ink: Color
        package var mark: Color
        package var accent: Color
        package var marksUnsure: Bool
        /// Every line has a frame, as something to choose.
        package var isChoice: Bool

        package init(letters: Letters, size: CGFloat = 24, ink: Color, mark: Color, accent: Color, marksUnsure: Bool = true, isChoice: Bool = false) {
            self.letters = letters
            self.size = size
            self.ink = ink
            self.mark = mark
            self.accent = accent
            self.marksUnsure = marksUnsure
            self.isChoice = isChoice
        }
    }

    private let lines: [ReadLine]
    private let open: TouchedSign?
    private let look: Look
    private let onTouch: (TouchedSign) -> Void

    package init(lines: [ReadLine], open: TouchedSign? = nil, look: Look, onTouch: @escaping (TouchedSign) -> Void = { _ in }) {
        self.lines = lines
        self.open = open
        self.look = look
        self.onTouch = onTouch
    }

    package func makeCoordinator() -> Page { Page() }

    package func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(CardAssetScheme(), forURLScheme: CardAssetPath.scheme)
        configuration.userContentController.add(context.coordinator, name: "touched")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.navigationDelegate = context.coordinator
        view.accessibilityIdentifier = "handwriting.typed"
        view.loadHTMLString(TypedLinesPage.html, baseURL: CardAssetPath.cardBaseURL)
        return view
    }

    package func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onTouch = onTouch
        context.coordinator.show(content, in: view)
    }

    package static func dismantleUIView(_ view: WKWebView, coordinator: Page) {
        // The page would keep its owner alive.
        view.configuration.userContentController.removeScriptMessageHandler(forName: "touched")
    }

    private var content: Page.Content {
        Page.Content(
            lines: lines.enumerated().map { number, line in
                switch line.kind {
                case .words: ["words": .text(line.words), "beside": line.isBeside ? .number(1) : .none]
                case .formula: [
                    "tex": .text(line.signs.tex), "marked": .text(TypedLinesPage.marked(line.signs)),
                    "unsure": .numbers(look.marksUnsure ? line.signs.indices.filter { line.signs[$0].isUnsure } : []),
                    "beside": line.isBeside ? .number(1) : .none,
                    "open": open?.line == number ? open?.sign.map { .number($0) } ?? .none : .none,
                ]
                }
            },
            look: [
                "ink": Self.css(look.ink), "mark": Self.css(look.mark), "accent": Self.css(look.accent), "font": look.letters.css,
                "size": look.letters.cssSize(look.size), "nothing": L("Nothing found here"),
                "frame": look.isChoice ? "1.5px solid \(Self.css(look.accent))" : "0",
            ]
        )
    }

    private static func css(_ colour: Color) -> String { UIColor(colour).amgiHexString() }

    // MARK: The page

    @MainActor
    package final class Page: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        enum Value: Equatable {
            case text(String), number(Int), numbers([Int]), none

            var forPage: Any? {
                switch self {
                case .text(let text): text
                case .number(let number): number
                case .numbers(let numbers): numbers
                case .none: nil
                }
            }
        }

        struct Content: Equatable {
            var lines: [[String: Value]] = []
            var look: [String: String] = [:]
        }

        var onTouch: ((TouchedSign) -> Void)?
        private var isReady = false
        private var isShowing = false
        private var wanted = Content()
        private var shown: Content?

        func show(_ content: Content, in view: WKWebView) {
            wanted = content
            guard isReady, !isShowing, shown != content else { return }
            isShowing = true
            let lines = content.lines.map { $0.compactMapValues(\.forPage) }
            view.callAsyncJavaScript("return await show(lines, look)", arguments: ["lines": lines, "look": content.look], in: nil, in: .page) { [weak self, weak view] result in
                guard let self else { return }
                self.isShowing = false
                switch result {
                case .success:
                    self.shown = content
                    if let view, self.wanted != content { self.show(self.wanted, in: view) }
                case .failure:
                    self.shown = nil
                    Log.reader.error("Failed to render handwriting text preview")
                }
            }
        }

        package func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isReady = true
            shown = nil
            show(wanted, in: webView)
        }

        package func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            isReady = false
            webView.loadHTMLString(TypedLinesPage.html, baseURL: CardAssetPath.cardBaseURL)
        }

        package func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any], let line = (body["line"] as? NSNumber)?.intValue,
                  let sign = (body["sign"] as? NSNumber)?.intValue else { return }
            let rect = ["x", "y", "width", "height"].compactMap { (body[$0] as? NSNumber)?.doubleValue }
            guard rect.count == 4 else { return }
            onTouch?(TouchedSign(
                line: line, sign: sign < 0 ? nil : sign, rect: CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3])
            ))
        }
    }
}
