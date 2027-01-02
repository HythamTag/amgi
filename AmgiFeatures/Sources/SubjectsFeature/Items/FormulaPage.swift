//
//  FormulaPage.swift
//  SubjectsFeature
//

import AmgiCardWeb
import AppShared
import CoreGraphics
import Foundation
import Handwriting
import SwiftUI
import WebKit

/// A formula as a PDF.
struct FormulaPicture: Sendable {
    var data: Data
    /// For letters of the size `FormulaPage.size`.
    var size: CGSize
    /// How much of it lies below the line.
    var depth: CGFloat

    /// At the end of the file, where every reader of PDFs passes over it: all
    /// of its letters are in it.
    nonisolated static let mark = Data("\n%amgi-formula-2\n".utf8)

    nonisolated static func isChecked(_ data: Data) -> Bool { data.suffix(mark.count) == mark }

    /// Something is in it. The letters of a formula are files, and a picture
    /// that is taken before they are read has the right size and no letters.
    nonisolated static func isDrawn(_ data: Data) -> Bool {
        guard let provider = CGDataProvider(data: data as CFData), let page = CGPDFDocument(provider)?.page(at: 1) else { return false }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return false }
        let factor = min(2, 600 / max(box.width, box.height)), width = max(Int(box.width * factor), 1), height = max(Int(box.height * factor), 1)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return true }
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: CGFloat(width) / box.width, y: CGFloat(height) / box.height)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return true }
        // The signs are almost black.
        return stride(from: 0, to: width * height * 4, by: 4).contains { bytes[$0] < 150 }
    }
}

/// A web page with nothing but one formula, drawn by the same MathJax as on
/// the cards.
@Observable @MainActor
final class FormulaPage: NSObject, WKNavigationDelegate {
    private(set) var isReady = false
    private(set) var problem: String?

    @ObservationIgnored private var webView: WKWebView?
    @ObservationIgnored private var wanted = ""
    /// One picture after the other: there is only one page for all of them.
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// Formulas that were drawn already, so a pasted formula that repeats does not go through MathJax again.
    @ObservationIgnored private var drawn: [String: FormulaPicture] = [:]

    /// Larger than on a page, so that thin lines are good in it.
    nonisolated static let size: CGFloat = 32
    /// There it is as large as typed words.
    nonisolated static let onPaper: CGFloat = 20 / size

    static let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        html, body { margin: 0; background: transparent; }
        body { font-size: 32px; color: #1C1C1E; display: flex; min-height: 100vh; }
        #formula { margin: auto; padding: 6px 8px; width: max-content; }
        </style>
        <script>
        window.MathJax = {
            tex: { packages: { '[+]': ['mathtools', 'html'], '[-]': ['noerrors', 'noundefined', 'textmacros'] } },
            loader: { load: ['[tex]/mathtools', '[tex]/html'], paths: { mathjax: 'amgi-asset://assets/mathjax/vendor' } },
            startup: { typeset: false },
            options: { enableMenu: false }
        };
        let last = 0;
        async function show(tex) {
            const mine = ++last;
            await MathJax.startup.promise;
            const box = document.getElementById('formula');
            if (!tex.trim()) { box.replaceChildren(); return {}; }
            let node, error = null;
            try {
                node = await MathJax.tex2chtmlPromise(tex, { em: 32, ex: 14, containerWidth: 1000, display: true });
                error = node.querySelector('mjx-merror')?.dataset.mjxError ?? null;
            } catch (problem) {
                error = problem.message;
            }
            if (mine !== last) return { old: true };
            if (error) return { error };
            box.replaceChildren(node);
            MathJax.startup.document.clear();
            MathJax.startup.document.updateDocument();
            // The page only asks for the letters once the formula has its place,
            // and until then it says that all of them are ready.
            box.getBoundingClientRect();
            await Promise.all([...document.fonts].map(face => face.load().catch(() => null)));
            await document.fonts.ready;
            if (mine !== last) return { old: true };
            node.style.margin = '0';
            // Something without a size stands on the line of the letters.
            const mark = document.createElement('span');
            mark.style.cssText = 'display: inline-block; width: 0; height: 0';
            node.append(mark);
            const line = mark.getBoundingClientRect().bottom;
            mark.remove();
            const area = box.getBoundingClientRect();
            return { x: area.x + scrollX, y: area.y + scrollY, width: area.width, height: area.height, depth: Math.max(area.bottom - line, 0) };
        }
        // Where each sign of the formula lies in it: number, x, y, width, height.
        function places() {
            const box = document.getElementById('formula'), area = box.getBoundingClientRect(), all = [];
            for (const node of box.querySelectorAll('[class]')) {
                const sign = [...node.classList].find((name) => /^s[0-9]+$/.test(name));
                if (!sign) continue;
                const place = node.getBoundingClientRect();
                all.push([Number(sign.slice(1)), place.x - area.x, place.y - area.y, place.width, place.height]);
            }
            return all;
        }
        </script>
        <script src="amgi-asset://assets/mathjax/vendor/tex-chtml-full.js"></script>
        </head><body><div id="formula"></div></body></html>
        """

    func attach(_ webView: WKWebView) {
        self.webView = webView
        webView.navigationDelegate = self
        load()
    }

    private func load() {
        isReady = false
        webView?.loadHTMLString(Self.html, baseURL: CardAssetPath.cardBaseURL)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        Task { await show(wanted) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    /// Where the formula is in the page, or `nil` when it can't be drawn.
    @discardableResult
    func show(_ tex: String) async -> (area: CGRect, depth: CGFloat)? {
        wanted = tex
        guard isReady, let webView else { return nil }
        do {
            let answer = try await webView.callAsyncJavaScript("return await show(tex)", arguments: ["tex": tex], in: nil, contentWorld: .page)
            guard let answer = answer as? [String: Any], answer["old"] == nil else { return nil }
            problem = answer["error"] as? String
            let numbers = ["x", "y", "width", "height", "depth"].compactMap { (answer[$0] as? NSNumber)?.doubleValue }
            guard numbers.count == 5, numbers[2] > 0, numbers[3] > 0 else { return nil }
            return (CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]), CGFloat(numbers[4]))
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    /// `nil` when it can't be drawn. Never an empty one.
    func picture(of tex: String) async -> FormulaPicture? {
        if let known = drawn[tex] { return known }
        let work = Task { [weak self, before = queue] () -> FormulaPicture? in
            await before?.value
            guard let self else { return nil }
            if let known = self.drawn[tex] { return known }
            let picture = await self.draw(tex)
            if let picture {
                if self.drawn.count >= 256 { self.drawn.removeAll(keepingCapacity: true) }
                self.drawn[tex] = picture
            }
            return picture
        }
        queue = Task { _ = await work.value }
        return await work.value
    }

    /// The same, with the place of every sign in it.
    func picture(of signs: [ReadSign]) async -> (picture: FormulaPicture, places: [Int: CGRect])? {
        let work = Task { [weak self, before = queue] () -> (picture: FormulaPicture, places: [Int: CGRect])? in
            await before?.value
            guard let self else { return nil }
            if let picture = await draw(signs.markedTeX) { return (picture, await places()) }
            // Some signs can't be marked. Then nobody can touch one.
            return await draw(signs.tex).map { ($0, [:]) }
        }
        queue = Task { _ = await work.value }
        return await work.value
    }

    private func places() async -> [Int: CGRect] {
        guard let answer = try? await webView?.callAsyncJavaScript("return places()", arguments: [:], in: nil, contentWorld: .page) as? [[NSNumber]] else { return [:] }
        var places: [Int: CGRect] = [:]
        for one in answer where one.count == 5 {
            let rect = CGRect(x: one[1].doubleValue, y: one[2].doubleValue, width: one[3].doubleValue, height: one[4].doubleValue)
            // A sign can have several parts.
            places[one[0].intValue] = places[one[0].intValue]?.union(rect) ?? rect
        }
        return places
    }

    private func draw(_ tex: String) async -> FormulaPicture? {
        // Together about three seconds, also for a page that is only opening.
        for wait in [0, 50, 100, 200, 400, 800, 1500] {
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
            guard isReady, let webView else { continue }
            guard let (area, depth) = await show(tex) else {
                if problem != nil { return nil }
                continue
            }
            let options = WKPDFConfiguration()
            options.rect = area
            // Someone types on, and it shows another formula by now.
            guard let data = try? await webView.pdf(configuration: options), wanted == tex else { continue }
            if await Task.detached(operation: { FormulaPicture.isDrawn(data) }).value { return FormulaPicture(data: data + FormulaPicture.mark, size: area.size, depth: depth) }
        }
        return nil
    }
}

struct FormulaWebView: UIViewRepresentable {
    let page: FormulaPage

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(CardAssetScheme(), forURLScheme: CardAssetPath.scheme)
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        page.attach(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
