//
//  SideMenu.swift
//  AppShared
//

package import Foundation
package import Observation
package import SwiftUI
import Theme

/// Whether the menu with all the places is there. On a wide screen it stands
/// beside the page, on a narrow one it comes over it for one choice.
@Observable @MainActor
package final class SideMenu {
    private static let key = "sideMenuPutAside"

    /// Room for the menu beside the page.
    package var isBeside = true {
        didSet { if isBeside != oldValue { isOver = false } }
    }
    /// Put aside by hand where there is room for it.
    private var isPutAside: Bool
    /// Over the page, where there is no room beside it.
    private var isOver = false

    @ObservationIgnored private let defaults: UserDefaults

    package init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isPutAside = defaults.bool(forKey: Self.key)
    }

    package var isVisible: Bool { isBeside ? !isPutAside : isOver }

    package func toggle() {
        guard isBeside else { return isOver.toggle() }
        isPutAside.toggle()
        defaults.set(isPutAside, forKey: Self.key)
    }

    /// After a choice only the page counts. A menu beside it stays.
    package func close() { isOver = false }
}

extension EnvironmentValues {
    /// `nil` on iPhone, where the places are in a bar at the bottom.
    @Entry package var sideMenu: SideMenu? = nil
}

extension View {
    /// The one way back to the menu, on every page that can stand beside it.
    package func sideMenuButton() -> some View { modifier(SideMenuButton()) }
}

private struct SideMenuButton: ViewModifier {
    @Environment(\.sideMenu) private var menu

    func body(content: Content) -> some View {
        content.toolbar {
            if let menu, !menu.isVisible {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Show Menu"), systemImage: "sidebar.leading") { menu.toggle() }
                        .accessibilityIdentifier("menu.show")
                }
            }
        }
    }
}
