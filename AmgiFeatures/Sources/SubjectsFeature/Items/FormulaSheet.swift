//
//  FormulaSheet.swift
//  SubjectsFeature
//

import AmgiCardWeb
import AppShared
import BrowseFeature
import Foundation
import SwiftUI
import Theme
import UI
import WebKit

/// Types a formula for a page and shows it as it will look.
struct FormulaSheet: View {
    struct Request: Identifiable {
        let id = UUID()
        /// The one to change, or nothing for a new one.
        var tex = ""
        let onDone: (_ tex: String, _ picture: FormulaPicture) -> Void
    }

    let request: Request

    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette
    @State private var tex: String
    @State private var page = FormulaPage()
    @State private var isDrawing = false

    init(request: Request) {
        self.request = request
        _tex = State(initialValue: request.tex)
    }

    private var isEmpty: Bool { tex.allSatisfy(\.isWhitespace) }

    var body: some View {
        NavigationStack {
            VStack(spacing: AmgiSpacing.lg) {
                FormulaWebView(page: page)
                    .frame(maxWidth: .infinity, minHeight: 120, maxHeight: .infinity)
                    .background(Color(uiColor: PaperTint.white.color), in: .rect(cornerRadius: AmgiRadius.control))
                    .overlay {
                        if isEmpty {
                            Text("Your formula shows up here.", bundle: .module)
                                .amgiFont(.body)
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                    .accessibilityLabel(L("Formula: \(tex)"))
                if let problem = page.problem { FormulaProblem(problem) }
                FormulaField(tex: $tex)
            }
            .padding(AmgiSpacing.lg)
            .background(palette.background)
            .navigationTitle(request.tex.isEmpty ? L("New Formula") : L("Change Formula"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { Task { await finish() } }
                        .disabled(isEmpty || page.problem != nil || !page.isReady || isDrawing)
                        .accessibilityIdentifier("formula.save")
                }
            }
        }
        .interactiveDismissDisabled(tex != request.tex)
        .task(id: tex) { await page.show(tex) }
    }

    private func finish() async {
        isDrawing = true
        defer { isDrawing = false }
        guard let drawn = await page.picture(of: tex) else { return }
        request.onDone(tex, drawn)
        dismiss()
    }
}

/// A formula as a PDF.
struct FormulaPicture: Sendable {
    var data: Data
    /// For letters of the size `FormulaPage.size`.
    var size: CGSize
    /// How much of it lies below the line.
    var depth: CGFloat
}

/// A web page with nothing but one formula, drawn by the same MathJax as on
/// the cards.
@Observable @MainActor
final class FormulaPage: NSObject, WKNavigationDelegate {
    private(set) var isReady = false
    private(set) var problem: String?

    @ObservationIgnored private var webView: WKWebView?
    @ObservationIgnored private var wanted = ""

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
            tex: { packages: { '[+]': ['mathtools'], '[-]': ['noerrors', 'noundefined', 'textmacros'] } },
            loader: { load: ['[tex]/mathtools'], paths: { mathjax: 'amgi-asset://assets/mathjax/vendor' } },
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
            await document.fonts.ready;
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

    func picture(of tex: String) async -> FormulaPicture? {
        guard let webView, let (area, depth) = await show(tex) else { return nil }
        let options = WKPDFConfiguration()
        options.rect = area
        do {
            return FormulaPicture(data: try await webView.pdf(configuration: options), size: area.size, depth: depth)
        } catch {
            problem = error.localizedDescription
            return nil
        }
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
