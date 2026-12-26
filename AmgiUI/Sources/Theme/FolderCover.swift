//
//  FolderCover.swift
//  Theme
//

public import SwiftUI

/// The colours of a folder as a book on a desk. A book looks the same at any
/// time of day.
extension FolderTint {
    private var cloth: (top: String, bottom: String) {
        switch self {
        case .blue: ("#4A74CC", "#22396F")
        case .purple: ("#8A5A9B", "#4C2B58")
        case .pink: ("#BC5A7B", "#752C48")
        case .red: ("#C4644A", "#8E3B26")
        case .orange: ("#B0762A", "#744A13")
        case .green: ("#3F8463", "#1F4D38")
        case .teal: ("#2F8490", "#13464E")
        case .gray: ("#7A756C", "#403D37")
        }
    }

    public var cover: LinearGradient {
        LinearGradient(colors: [.fromHex(cloth.top), .fromHex(cloth.bottom)], startPoint: .topLeading, endPoint: .bottom)
    }

    /// The same colours on something wide.
    public var banner: LinearGradient {
        LinearGradient(colors: [.fromHex(cloth.bottom), .fromHex(cloth.top)], startPoint: .leading, endPoint: .bottomTrailing)
    }

    /// The darkest of the cover, for words on something white.
    public var deep: Color { .fromHex(cloth.bottom) }

    /// What a folder gets by itself. The colours that are easy to tell apart
    /// come first.
    public static let covers: [FolderTint] = [.blue, .red, .green, .purple, .teal, .orange, .pink]
}

public enum BookLook {
    /// Where the cover bends at the back of a book.
    public static let spine = LinearGradient(
        stops: [
            .init(color: .black.opacity(0.26), location: 0), .init(color: .black.opacity(0.08), location: 0.7),
            .init(color: .white.opacity(0.18), location: 1),
        ],
        startPoint: .leading, endPoint: .trailing
    )

    /// The sheets below the first one.
    public static let sheetBelow = Color.fromHex("#EAE6DD")

    /// A sheet on the desk. At night it is not as bright.
    public static func paper(in scheme: ColorScheme) -> Color { .fromHex(scheme == .dark ? "#EFEBE2" : "#FFFFFF") }

    /// Words on a sheet, at any time of day.
    public static let ink = Color.fromHex("#22201C")

    /// Lines and words printed on a cover.
    public static let print = Color.white
}
