//
//  SideMenu.swift
//  AppShared
//

package import Foundation
package import Observation
package import SwiftUI
import Theme
import UIKit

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
        .background { if let menu { BarMargin(hasMenuBeside: menu.isBeside && menu.isVisible) } }
    }
}

/// The system leaves no room before the title of a page that does not begin at
/// the edge of the window, as beside the menu. This gives it the same room as
/// at the other side.
private struct BarMargin: UIViewControllerRepresentable {
    /// Only so that it looks again when the menu comes or goes.
    let hasMenuBeside: Bool

    func makeUIViewController(context: Context) -> Watcher { Watcher() }

    func updateUIViewController(_ watcher: Watcher, context: Context) { watcher.lookAgain() }

    final class Watcher: UIViewController {
        override func loadView() {
            let view = UIView()
            view.isUserInteractionEnabled = false
            self.view = view
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            lookAgain()
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            lookAgain()
        }

        /// The bar gets its margins only after its pages.
        func lookAgain() {
            apply()
            Task { [weak self] in self?.apply() }
        }

        private func apply() {
            guard let bar = navigationController?.navigationBar else { return }
            let margins = bar.directionalLayoutMargins
            if margins.leading < margins.trailing { bar.directionalLayoutMargins.leading = margins.trailing }
        }
    }
}
