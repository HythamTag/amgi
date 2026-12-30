//
//  PaletteEnvironment.swift
//  Theme
//
//  Created by Vladimir Gusev on 28.04.2026.
//

public import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

public extension EnvironmentValues {
    @Entry var palette: Palette = .vividLight
}

public extension View {
    /// Apply at the app's root view. Reads `ThemeManager`, writes the resolved
    /// `Palette` into the environment, and makes the window light or dark.
    func themedRoot(manager: ThemeManager = .shared) -> some View {
        modifier(ThemedRootModifier(manager: manager))
    }
}

private struct ThemedRootModifier: ViewModifier {
    @Bindable var manager: ThemeManager
    @Environment(\.colorScheme) private var systemScheme

    func body(content: Content) -> some View {
        let palette = manager.palette(for: systemScheme)
        content
            .environment(\.palette, palette)
            // One blue: without this, buttons would have the one of the system.
            .tint(palette.accent)
            #if canImport(UIKit) && !os(watchOS)
            .background { WindowScheme(manager: manager, scheme: manager.windowScheme, shown: systemScheme).accessibilityHidden(true) }
            #else
            .preferredColorScheme(manager.windowScheme)
            #endif
    }
}

#if canImport(UIKit) && !os(watchOS)
/// Light or dark for the whole window. `preferredColorScheme` would leave out
/// what covers the screen already, and sheets and menus above it.
private struct WindowScheme: UIViewRepresentable {
    let manager: ThemeManager
    let scheme: ColorScheme?
    /// Of the window now. When it changes, the iPad may have changed.
    let shown: ColorScheme

    func makeUIView(context: Context) -> WindowSchemeView { WindowSchemeView(manager: manager) }

    func updateUIView(_ view: WindowSchemeView, context: Context) {
        view.style = switch scheme {
        case .light: .light
        case .dark: .dark
        default: .unspecified
        }
        Task { [weak view] in view?.lookAtSystem() }
    }
}

final class WindowSchemeView: UIView {
    var style = UIUserInterfaceStyle.unspecified {
        // Not in the middle of an update: every view in the window changes.
        didSet { if style != oldValue { Task { [weak self] in self?.apply() } } }
    }

    private let manager: ThemeManager

    init(manager: ThemeManager) {
        self.manager = manager
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        // The iPad gets dark while the app is away, or under its own panels.
        NotificationCenter.default.addObserver(self, selector: #selector(returned), name: UIScene.didActivateNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        apply()
        Task { [weak self] in self?.lookAtSystem() }
    }

    private func apply() {
        guard let window, window.overrideUserInterfaceStyle != style else { return }
        window.overrideUserInterfaceStyle = style
    }

    @objc private func returned() { lookAtSystem() }

    /// The scene is above the window, so it does not know what the app chose.
    func lookAtSystem() {
        guard let scene = window?.windowScene else { return }
        let now: ColorScheme = scene.traitCollection.userInterfaceStyle == .dark ? .dark : .light
        if manager.systemScheme != now { manager.systemScheme = now }
    }
}
#endif
