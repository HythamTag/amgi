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
        case .blue: ("#2F6FE0", "#5B92F2")
        case .purple: ("#8E5BD6", "#AB82E8")
        case .pink: ("#CF4A8C", "#E673AB")
        case .red: ("#C93C37", "#EB6A64")
        case .orange: ("#B8620B", "#E8953F")
        case .green: ("#2C8443", "#56B870")
        case .teal: ("#0F7F88", "#3FB4BE")
        case .gray: ("#636366", "#98989D")
        }
    }
}
