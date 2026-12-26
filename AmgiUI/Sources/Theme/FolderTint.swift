//
//  FolderTint.swift
//  Theme
//

public import SwiftUI

/// The colours a folder can have. They tell folders apart, so they are the
/// same in every theme; the dark ones are a little lighter.
public enum FolderTint: String, CaseIterable, Identifiable, Sendable {
    case blue, purple, pink, red, orange, green, teal, gray

    public var id: String { rawValue }

    public func color(in scheme: ColorScheme) -> Color {
        Color.fromHex(scheme == .dark ? hex.dark : hex.light)
    }

    private var hex: (light: String, dark: String) {
        switch self {
        case .blue: ("#2F5BB8", "#7FA2EE")
        case .purple: ("#7A4A91", "#BB91D0")
        case .pink: ("#B24470", "#E588AC")
        case .red: ("#B4472F", "#E5866E")
        case .orange: ("#A0601A", "#E0A458")
        case .green: ("#2F7350", "#6FBA91")
        case .teal: ("#1C6C77", "#61B5C0")
        case .gray: ("#625E57", "#A8A297")
        }
    }
}
