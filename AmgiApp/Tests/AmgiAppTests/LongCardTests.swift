import AnkiClients
import AnkiKit
import Dependencies
import Foundation
import SwiftUI
import Testing
import UIKit
import WebKit
@testable import BrowseFeature
@testable import ReviewFeature

@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct LongCardTests {
    private func show(_ controller: UIViewController) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    @Test(arguments: [false, true], [false, true])
    func wideMathRemainsReachable(top: Bool, display: Bool) async throws {
        try await withDependencies {
            $0.mediaClient.folderURL = { nil }
        } operation: {
            let equation = String(repeating: "x^2+", count: 48) + "z"
            let formula = display ? "\\[\(equation)\\]" : "\\(\\begin{aligned}a &amp;= \(equation) \\\\ b &amp;= 2\\end{aligned}\\)"
            let html = formula + String(repeating: "<p>line</p>", count: 100) + "<p id='end'>End</p>"
            let card = CardWebView(html: html, autoplayEnabled: false, contentAlignment: top ? .top : .center)
            let coordinator = card.makeCoordinator()
            let web = card.makeWebView(coordinator: coordinator)
            let controller = UIViewController()
            controller.view.addSubview(web)
            web.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
            let window = try show(controller)
            defer {
                window.isHidden = true
                CardWebView.dismantleWebView(web, coordinator: coordinator)
            }
            card.updateWebView(web, coordinator: coordinator)
            let deadline = ContinuousClock.now.advanced(by: .seconds(10))
            while try await web.evaluateJavaScript("!!document.querySelector('mjx-math')") as? Bool != true {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(50))
            }
            let result = try await web.callAsyncJavaScript("""
                await document.fonts.ready;
                await new Promise(requestAnimationFrame);
                const frame = document.getElementById('qa');
                const math = frame.querySelector('mjx-math');
                const bounds = frame.getBoundingClientRect();
                const start = math.getBoundingClientRect();
                const overflow = getComputedStyle(frame).overflowX;
                frame.scrollLeft = frame.scrollWidth;
                await new Promise(requestAnimationFrame);
                const right = math.getBoundingClientRect().right;
                frame.scrollLeft = 0;
                const end = document.getElementById('end');
                end.scrollIntoView({ block: 'end' });
                await new Promise(requestAnimationFrame);
                const last = end.getBoundingClientRect();
                return {
                    wide: start.width > bounds.width,
                    scrollable: overflow === 'auto' || overflow === 'scroll',
                    leftVisible: start.left >= bounds.left - 1 && start.top >= 0,
                    rightVisible: right <= bounds.right + 1 && right > bounds.left,
                    endVisible: last.bottom <= innerHeight + 1 && last.top >= 0
                };
                """, arguments: [:], in: nil, contentWorld: .page)
            let checks = try #require(result as? [String: Bool])
            for (name, passed) in checks { #expect(passed, "\(name)") }
        }
    }

    /// The editor's page in the real web view.
    private func editor(_ html: [String], _ body: (CardEditorPage, WKWebView, @escaping (String) async throws -> Any?) async throws -> Void) async throws {
        try await withDependencies {
            $0.mediaClient.folderURL = { nil }
        } operation: {
            let page = CardEditorPage()
            page.show(names: ["Front", "Back"], values: html, css: ".card p { margin: 0 }")
            #expect(page.waiting == ["Question", "Answer"], "an empty screen looks as if something was missing")
            let window = try show(UIHostingController(rootView: CardEditorWebView(page: page)))
            defer { window.isHidden = true }
            @MainActor func find(_ view: UIView) -> WKWebView? {
                if let web = view as? WKWebView { return web }
                for child in view.subviews {
                    if let web = find(child) { return web }
                }
                return nil
            }
            let deadline = ContinuousClock.now.advanced(by: .seconds(15))
            var web: WKWebView?
            while web == nil {
                try #require(ContinuousClock.now < deadline)
                web = window.rootViewController.flatMap { find($0.view) }
                try await Task.sleep(for: .milliseconds(50))
            }
            let view = try #require(web)
            while try await view.evaluateJavaScript("document.querySelectorAll('.amgi-content').length") as? Int != 2 {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(50))
            }
            while !page.waiting.isEmpty {
                try #require(ContinuousClock.now < deadline)
                try await Task.sleep(for: .milliseconds(20))
            }
            try await body(page, view) { script in
                try await view.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
            }
        }
    }

    @Test func theEditorShowsAndChangesTheFields() async throws {
        let front = "<p class=\"a\">One <b>two</b> \\(x^2\\)</p>"
        try await editor([front, ""]) { page, web, run in
            var news: [Int: String] = [:]
            page.onInput = { news[$0] = $1 }
            let deadline = ContinuousClock.now.advanced(by: .seconds(10))
            while try await web.evaluateJavaScript("!!document.querySelector('.amgi-math mjx-math')") as? Bool != true {
                try #require(ContinuousClock.now < deadline, "the formula is drawn")
                try await Task.sleep(for: .milliseconds(50))
            }
            await page.finish()
            #expect(news.isEmpty, "looking at a card must not change it")

            _ = try await run("""
                const field = document.querySelectorAll('.amgi-content')[1];
                field.focus();
                const range = document.createRange();
                range.selectNodeContents(field);
                getSelection().removeAllRanges();
                getSelection().addRange(range);
                document.execCommand('insertText', false, 'a < b');
                """)
            await page.finish()
            #expect(news == [1: "a &lt; b"])

            _ = try await run("document.querySelector('.amgi-math').click()")
            while page.formula == nil {
                try #require(ContinuousClock.now < deadline, "a tap opens the formula")
                try await Task.sleep(for: .milliseconds(50))
            }
            #expect(page.formula == .init(tex: "x^2", isBlock: false))
            page.change(.init(tex: "\\frac{1}{", isBlock: false))
            while page.formulaError == nil {
                try #require(ContinuousClock.now < deadline, "a mistake is shown")
                try await Task.sleep(for: .milliseconds(50))
            }
            page.change(.init(tex: "\\frac{1}{2}", isBlock: true))
            await page.finish()
            #expect(news[0] == "<p class=\"a\">One <b>two</b> \\[\\frac{1}{2}\\]</p>")
        }
    }

    @Test func nothingInACardRunsInTheEditor() async throws {
        try await editor(["<img src=\"none.png\" onerror=\"window.hit = 1\">", ""]) { _, _, run in
            try await Task.sleep(for: .milliseconds(500))
            #expect(try await run("return window.hit === undefined") as? Bool == true)
        }
    }
}
