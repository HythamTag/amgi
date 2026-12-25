//
//  ProminentButtonStyle.swift
//  Theme
//

public import SwiftUI

/// The system's filled button in the colour of the theme, dark enough for the
/// white letters on it.
public struct AmgiProminentButtonStyle: PrimitiveButtonStyle {
    @Environment(\.palette) private var palette

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .buttonStyle(.borderedProminent)
            .tint(palette.accentFill)
    }
}

extension PrimitiveButtonStyle where Self == AmgiProminentButtonStyle {
    public static var amgiProminent: AmgiProminentButtonStyle { AmgiProminentButtonStyle() }
}
