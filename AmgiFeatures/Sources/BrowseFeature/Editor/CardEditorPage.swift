//
//  CardEditorPage.swift
//  BrowseFeature
//

import AmgiCardWeb
import AppCore
import AppShared
import Foundation
import OSLog
import SwiftUI
import Theme
import WebKit

/// The page that shows and changes the fields of a card, seen from the app.
/// `CardEditor.html` does the work; this passes orders and news.
@Observable
@MainActor
final class CardEditorPage: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    struct Style: Equatable {
        var bold = false, italic = false, underline = false, list = false
        var canUndo = false, canRedo = false
    }

    struct Formula: Equatable {
        var tex = ""
        /// Stands on its own line.
        var isBlock = false
    }

    struct Look: Equatable {
        var isDark: Bool
        var colors: [String: String]
    }

    enum Command: String {
        case bold, italic, underline, undo, redo
        case list = "insertUnorderedList"
    }

    private(set) var style = Style()
    /// The field with the cursor.
    private(set) var activeField: Int?
    /// The formula that is being changed.
    private(set) var formula: Formula?
    /// The paper for it. Every formula that is opened gets its own.
    private(set) var writing: FormulaWriting?
    /// What is wrong with it.
    private(set) var formulaError: String?
    /// The names of the fields until the page shows them. It takes a moment
    /// to start, and an empty screen looks as if something was missing.
    private(set) var waiting: [String] = []

    @ObservationIgnored var onInput: ((_ field: Int, _ html: String) -> Void)?
    @ObservationIgnored var onPicture: ((Data) -> Void)?

    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var fields: [[String: String]] = []
    @ObservationIgnored private var css = ""
    @ObservationIgnored private var look: Look?
    /// The last change of a formula that is on its way.
    @ObservationIgnored private var changing: Task<Void, Never>?

    // MARK: Orders

    /// Shows these fields. Steps back are forgotten.
    func show(names: [String], values: [String], css: String) {
        fields = zip(names, values).map { ["name": Self.title(of: $0), "html": $1] }
        self.css = css
        if !isReady { waiting = names.map(Self.title) }
        formula = nil
        sendLook()
        sendFields()
    }

    func setLook(_ look: Look) {
        guard look != self.look else { return }
        self.look = look
        sendLook()
    }

    func perform(_ command: Command) {
        run("amgiEditor.format(command)", ["command": command.rawValue])
    }

    func insertPicture(named name: String) {
        let safe = name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        run("amgiEditor.insert(html)", ["html": "<img src=\"\(safe)\">"])
    }

    /// Hides the chosen text on the question side.
    func hideSelection() {
        run("amgiEditor.hide(amgiEditor.highestGap() + 1)")
    }

    /// Puts a new formula at the cursor, or makes one of the chosen text.
    func addFormula() {
        run("amgiEditor.insertFormula('', false)")
    }

    func change(_ changed: Formula) {
        guard formula != nil, changed != formula else { return }
        formula = changed
        inOrder { [self] in
            let error = await result("return await amgiEditor.setFormula(tex, isBlock)", ["tex": changed.tex, "isBlock": changed.isBlock])
            if formula == changed { formulaError = error as? String }
        }
    }

    func closeFormula() {
        formula = nil
        formulaError = nil
        inOrder { [self] in _ = await result("amgiEditor.closeFormula()", [:]) }
    }

    func deleteFormula() {
        formula = nil
        formulaError = nil
        inOrder { [self] in _ = await result("amgiEditor.deleteFormula()", [:]) }
    }

    /// A formula takes a moment to be drawn. Without this, "Save" right after
    /// the last letter would save the formula before it.
    private func inOrder(_ work: @escaping () async -> Void) {
        let before = changing
        changing = Task {
            await before?.value
            await work()
        }
    }

    /// Closes what is open and hands over the last changes. News from the
    /// page may still be on their way when a button is tapped.
    func finish() async {
        await changing?.value
        let values = await result("return amgiEditor.finish()", [:]) as? [Any] ?? []
        formula = nil
        formulaError = nil
        for (field, html) in values.enumerated() {
            if let html = html as? String { receive("input", ["field": field, "html": html]) }
        }
    }

    /// The names of the usual fields, in plain words.
    static func title(of name: String) -> String {
        switch name {
        case "Front": L("Question")
        case "Back": L("Answer")
        default: name
        }
    }

    // MARK: Page

    static let html: String = {
        guard let url = Bundle.module.url(forResource: "CardEditor", withExtension: "html"),
              let html = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("CardEditor.html is missing")
            return ""
        }
        return html
    }()

    func attach(_ webView: WKWebView) {
        self.webView = webView
        load()
    }

    private func load() {
        isReady = false
        webView?.loadHTMLString(Self.html, baseURL: CardAssetPath.cardBaseURL)
    }

    private func sendLook() {
        guard isReady, let look else { return }
        run("amgiEditor.look({ css, isDark, colors })", ["css": css, "isDark": look.isDark, "colors": look.colors])
    }

    private func sendFields() {
        guard isReady, !fields.isEmpty else { return }
        Task {
            _ = await result("amgiEditor.load({ list, hint })", ["list": fields, "hint": L("Empty")])
            waiting = []
        }
    }

    private func run(_ script: String, _ arguments: [String: Any] = [:]) {
        Task { _ = await result(script, arguments) }
    }

    private func result(_ script: String, _ arguments: [String: Any]) async -> Any? {
        guard let webView, isReady else { return nil }
        do {
            return try await webView.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page)
        } catch {
            Log.browse.error("Card editor: \(error)")
            return nil
        }
    }

    // MARK: News

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        receive(type, body)
    }

    func receive(_ type: String, _ body: [String: Any]) {
        switch type {
        case "ready":
            isReady = true
            sendLook()
            sendFields()
        case "input":
            guard let field = body["field"] as? Int, let html = body["html"] as? String else { return }
            if fields.indices.contains(field) { fields[field]["html"] = html }
            onInput?(field, html)
        case "state":
            let field = body["field"] as? Int ?? -1
            activeField = field < 0 ? nil : field
            func isOn(_ key: String) -> Bool { body[key] as? Bool ?? false }
            style = Style(
                bold: isOn("bold"), italic: isOn("italic"), underline: isOn("underline"), list: isOn("list"),
                canUndo: isOn("canUndo"), canRedo: isOn("canRedo")
            )
        case "formula":
            formulaError = nil
            let opened = Formula(tex: body["tex"] as? String ?? "", isBlock: body["isBlock"] as? Bool ?? false)
            writing = FormulaWriting(tex: opened.tex)
            formula = opened
        case "formulaClosed":
            formula = nil
            formulaError = nil
        case "picture":
            guard let text = body["data"] as? String, let data = Data(base64Encoded: text) else { return }
            onPicture?(data)
        default:
            break
        }
    }

    /// The page never goes anywhere else.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.navigationType == .other ? .allow : .cancel
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        load()
    }
}

#if canImport(UIKit)
struct CardEditorWebView: UIViewRepresentable {
    let page: CardEditorPage

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var colorScheme

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(CardAssetScheme(), forURLScheme: CardAssetPath.scheme)
        configuration.userContentController.add(page, name: "amgiEditor")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.keyboardDismissMode = .interactive
        view.navigationDelegate = page
        page.setLook(look)
        page.attach(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        page.setLook(look)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: ()) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "amgiEditor")
    }

    private var look: CardEditorPage.Look {
        CardEditorPage.Look(isDark: colorScheme == .dark, colors: [
            "text": palette.textPrimary.css, "secondary": palette.textSecondary.css,
            "tertiary": palette.textTertiary.css, "surface": palette.surface.css, "accent": palette.accent.css,
            "accent-soft": palette.accentSoft.css, "danger": palette.danger.css,
        ])
    }
}
#else
struct CardEditorWebView: View {
    let page: CardEditorPage
    var body: some View { Color.clear }
}
#endif
