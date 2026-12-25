//
//  SlideColour.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UIKit

/// What someone chose for the pages of all PDFs. The files stay as they are:
/// only the screen shows them like this.
package enum SlideColour: String, CaseIterable, Identifiable, Sendable {
    case white, warm, night
    /// White by day, and night when the iPad is dark.
    case automatic

    package static let key = "subjects.slideColour"

    package var id: String { rawValue }

    package var label: String {
        switch self {
        case .white: L("White")
        case .warm: L("Warm")
        case .night: L("Night")
        case .automatic: L("Like the iPad")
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

    /// Before a view can say how it is.
    @MainActor
    static var shownNow: PrintColour {
        let chosen = UserDefaults.standard.string(forKey: key).flatMap(SlideColour.init) ?? .white
        return chosen.shown(isDark: UITraitCollection.current.userInterfaceStyle == .dark)
    }
}

/// How a printed page is drawn.
enum PrintColour: Hashable, Sendable {
    case white, warm, night

    var tint: PaperTint {
        switch self {
        case .white: .white
        case .warm: .cream
        case .night: .black
        }
    }
}

extension View {
    /// The pages of this document change with the choice, and with the iPad.
    func slideColour(of model: DocumentModel) -> some View { modifier(SlideColourFollower(model: model)) }
}

private struct SlideColourFollower: ViewModifier {
    let model: DocumentModel

    @AppStorage(SlideColour.key) private var chosen = SlideColour.white
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.onChange(of: chosen.shown(isDark: scheme == .dark), initial: true) { _, new in model.colour = new }
    }
}

/// In the menu of a PDF.
struct SlideColourMenu: View {
    @AppStorage(SlideColour.key) private var chosen = SlideColour.white

    var body: some View {
        Menu(L("Slide Colour"), systemImage: "circle.lefthalf.filled") {
            Section(L("Only on the screen, never in the PDF")) {
                Picker(L("Slide Colour"), selection: $chosen) {
                    ForEach(SlideColour.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.inline)
            }
        }
        .accessibilityIdentifier("subjects.slideColour")
    }
}
