//
//  ColorStyle.swift
//  BrowseFeature
//

import SwiftUI

extension Color {
    /// The colour in the words of a web page.
    var css: String {
        let color = resolve(in: EnvironmentValues())
        let parts = [color.red, color.green, color.blue].map { String(Int((min(max($0, 0), 1) * 255).rounded())) }
        return "rgb(\(parts.joined(separator: " ")) / \(color.opacity))"
    }
}
