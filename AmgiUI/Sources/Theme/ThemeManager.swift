//
//  ThemeManager.swift
//  Theme
//
//  Created by Vladimir Gusev on 28.04.2026.
//

public import Foundation
public import SwiftUI

/// Main-actor isolated rather than `@unchecked Sendable`: `themeID` and
/// `appearance` are mutable, observable, and reachable from a global
/// singleton, so the old annotation asserted a safety that wasn't there —
/// and suppressed the one check that would have caught a cross-actor write
/// corrupting the observation registrar.
@MainActor
@Observable
public final class ThemeManager {
    public static let shared = ThemeManager()

    public var themeID: ThemeID {
        didSet { defaults.set(themeID.rawValue, forKey: Keys.themeID) }
    }

    public var appearance: Appearance {
        didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    /// While a document is open: as light or dark as its pages, with
    /// everything around them. It is not kept.
    public var pageScheme: ColorScheme?

    /// How the iPad itself is, whatever the app shows.
    public internal(set) var systemScheme = ColorScheme.light

    /// What someone chose for the app.
    public var appScheme: ColorScheme { chosenScheme ?? systemScheme }

    /// What the window has to be. `nil` follows the iPad.
    var windowScheme: ColorScheme? { pageScheme ?? chosenScheme }

    private var chosenScheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private let defaults: UserDefaults
    private let registry: ThemeRegistry

    public init(defaults: UserDefaults = .amgiAppGroup, registry: ThemeRegistry = .shared) {
        self.defaults = defaults
        self.registry = registry
        // First-upgrade backfill: read the legacy "theme.selection" key when
        // the new "theme.id" key isn't present yet. The didSet on themeID
        // will write the new key on the next change, so this only fires once.
        let storedRaw = defaults.string(forKey: Keys.themeID)
            ?? defaults.string(forKey: Keys.legacyTheme)
        let stored = storedRaw.map(ThemeID.init(rawValue:))
        let storedAppearance = defaults.string(forKey: Keys.appearance).flatMap(Appearance.init(rawValue:))
        // Unknown IDs are fine — registry.palette(id:scheme:) falls back to Minimal.
        self.themeID = stored ?? .paper
        self.appearance = storedAppearance ?? .system
    }

    public func palette(for systemScheme: ColorScheme) -> Palette {
        registry.palette(id: themeID, scheme: windowScheme ?? systemScheme)
    }

    private enum Keys {
        static let themeID = "theme.id"
        static let legacyTheme = "theme.selection"
        static let appearance = "theme.appearance"
    }
}
