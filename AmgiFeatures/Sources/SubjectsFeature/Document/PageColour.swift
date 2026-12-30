//
//  PageColour.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// What someone chose for the pages: all of them, or those of one document.
/// The files stay as they are, only the screen shows them like this. The look
/// of the app is another choice.
enum PageColour: String, CaseIterable, Codable, Identifiable, Sendable {
    case white, warm, night
    /// Night while the app is dark.
    case automatic

    static let key = "subjects.slideColour"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .white: L("White")
        case .warm: L("Warm")
        case .night: L("Night")
        case .automatic: L("Like the App")
        }
    }

    var symbol: String {
        switch self {
        case .white: "sun.max"
        case .warm: "sunset"
        case .night: "moon"
        case .automatic: "circle.lefthalf.filled"
        }
    }

    func shown(isDark: Bool) -> PrintColour {
        switch self {
        case .white: .white
        case .warm: .warm
        case .night: .night
        case .automatic: isDark ? .night : .white
        }
    }

    /// The one for all documents.
    static var ofAll: PageColour { UserDefaults.standard.string(forKey: key).flatMap(PageColour.init) ?? .white }

    /// Before a view can say how it is.
    @MainActor
    static func shownNow(_ own: PageColour?) -> PrintColour { (own ?? ofAll).shown(isDark: ThemeManager.shared.appScheme == .dark) }
}

/// How pages are drawn on the screen.
enum PrintColour: Hashable, Sendable {
    case white, warm, night

    /// Of a printed page.
    var tint: PaperTint { shown(.white) }

    /// Own paper goes along. What is dark already, or has a colour that
    /// someone chose, stays as far as it can.
    func shown(_ paper: PaperTint) -> PaperTint {
        switch self {
        case .white: paper
        case .warm: paper == .white ? .cream : paper
        case .night: paper.isDark && paper != .black ? paper : .night
        }
    }
}

extension EnvironmentValues {
    /// Of the document that is open, also for the papers beside its pages.
    @Entry var pageColour = PrintColour.white
}

extension DocumentModel {
    /// The bars and everything else around the pages follow them.
    var pageScheme: ColorScheme {
        let isDark = colour == .night || (document == nil && index.sheets.first?.paper.tint.isDark == true)
        return isDark ? .dark : .light
    }
}

extension View {
    /// The pages of this document change with the choice, and with the app.
    func pageColour(of model: DocumentModel) -> some View { modifier(PageColourFollower(model: model)) }
}

private struct PageColourFollower: ViewModifier {
    let model: DocumentModel

    @AppStorage(PageColour.key) private var all = PageColour.white

    func body(content: Content) -> some View {
        let shown = (model.ownColour ?? all).shown(isDark: ThemeManager.shared.appScheme == .dark)
        content
            .environment(\.pageColour, shown)
            .onChange(of: shown, initial: true) { _, new in if model.colour != new { model.colour = new } }
    }
}

/// The first line of the menu of a document.
struct PageColourMenu: View {
    let model: DocumentModel

    @AppStorage(PageColour.key) private var all = PageColour.white

    private var chosen: PageColour { model.ownColour ?? all }

    var body: some View {
        Menu {
            Section(L("Only on the screen, never in the file")) {
                Picker(L("Page Colour"), selection: Binding(get: { chosen }, set: { choose($0) })) {
                    ForEach(PageColour.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Toggle(onlyHere, isOn: Binding(get: { model.ownColour != nil }, set: { keepHere($0) }))
                .accessibilityIdentifier("document.colour.own")
        } label: {
            Text("Page Colour", bundle: .module)
            Text(chosen.label)
            Image(systemName: chosen.symbol)
        }
        .accessibilityIdentifier("document.colour")
    }

    private var onlyHere: String {
        switch model.file.kind {
        case nil: L("Only This PDF")
        case .pages: L("Only This Notebook")
        case .board: L("Only This Board")
        case .map: L("Only This Map")
        }
    }

    private func choose(_ new: PageColour) {
        guard model.ownColour == nil else { return model.setOwnColour(new) }
        if model.colourOfOthers == nil { model.colourOfOthers = all }
        all = new
    }

    private func keepHere(_ isOnlyHere: Bool) {
        model.setOwnColour(isOnlyHere ? chosen : nil)
        // It was meant for this one, so the others are as they were.
        if isOnlyHere, let old = model.colourOfOthers { all = old }
        model.colourOfOthers = nil
    }
}
