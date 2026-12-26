//
//  SideMenuLayout.swift
//  RootFeature
//

import AppShared
import CoreGraphics
import SwiftUI
import Theme
import UI

/// The menu beside the page, or over it on an upright iPad and in a narrow
/// window. Never both a menu and a bar with the same places.
struct SideMenuLayout<Rows: View, Page: View>: View {
    let menu: SideMenu
    /// On iPhone there is only the page.
    let hasMenu: Bool
    @ViewBuilder let rows: Rows
    @ViewBuilder let page: Page

    @Environment(\.palette) private var palette

    private static var width: CGFloat { 300 }
    /// With less, a page beside the menu gets too narrow.
    private static var roomForBoth: CGFloat { 1100 }

    private var isBeside: Bool { hasMenu && menu.isBeside && menu.isVisible }
    private var isOver: Bool { hasMenu && !menu.isBeside && menu.isVisible }

    var body: some View {
        // The page stays the same view, whatever the menu does.
        HStack(spacing: 0) {
            if isBeside {
                list.transition(AmgiMotion.slide(from: .leading))
            }
            page.accessibilityHidden(isOver)
        }
        .background(palette.background.ignoresSafeArea())
        .overlay(alignment: .leading) { over }
        .animation(AmgiMotion.standard, value: menu.isVisible)
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.roomForBoth } action: { hasRoom in
            // At the start and when the iPad turns, it is just there.
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { menu.isBeside = hasRoom }
        }
        .environment(\.sideMenu, hasMenu ? menu : nil)
    }

    private var list: some View {
        rows
            .frame(width: Self.width)
            .background(palette.shade.ignoresSafeArea())
            .overlay(alignment: .trailing) { palette.border.frame(width: 1).ignoresSafeArea() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("menu")
    }

    @ViewBuilder
    private var over: some View {
        if isOver {
            ZStack(alignment: .leading) {
                Button { menu.close() } label: {
                    palette.background.opacity(0.7)
                        .ignoresSafeArea()
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(L("Close Menu"))
                .accessibilityIdentifier("menu.close")
                .transition(.opacity)
                list
                    .amgiChromeShadow(Rectangle(), radius: 24, opacity: 0.18)
                    .simultaneousGesture(swipeAway)
                    .transition(AmgiMotion.slide(from: .leading))
            }
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { menu.close() }
        }
    }

    private var swipeAway: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { drag in
            let move = drag.translation
            if move.width < -60, move.width.magnitude > move.height.magnitude * 2 { menu.close() }
        }
    }
}
