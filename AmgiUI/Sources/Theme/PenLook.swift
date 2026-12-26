//
//  PenLook.swift
//  Theme
//

public import SwiftUI

/// What the drawn pens of the pen bar are made of. A real pen looks the same
/// in every theme; at night it is only a little darker.
public enum PenLook: Sendable {
    case light, middle, shade, edge
    case metal, metalShade
    case wood

    public func color(in scheme: ColorScheme) -> Color {
        Color.fromHex(scheme == .dark ? hex.dark : hex.light)
    }

    private var hex: (light: String, dark: String) {
        switch self {
        case .light: ("#FFFFFF", "#E9E9ED")
        case .middle: ("#F1F1F4", "#D0D0D6")
        case .shade: ("#D3D4DA", "#A2A3AB")
        case .edge: ("#B5B7C0", "#6E7079")
        case .metal: ("#C9CCD3", "#C3C6CE")
        case .metalShade: ("#7C808A", "#6C707A")
        case .wood: ("#EBCB9C", "#D9B683")
        }
    }

    /// The tip of the pen that asks for an answer.
    public static let answer = LinearGradient(
        colors: [Color.fromHex("#5B8DEF"), Color.fromHex("#9B5DE5"), Color.fromHex("#E667A8")],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}
