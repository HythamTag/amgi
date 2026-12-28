//
//  BothSides.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// Two papers to compare, each with its name above. Where there is no room for
/// both, one at a time.
struct BothSides<First: View, Second: View>: View {
    let first: String
    let second: String
    /// Says more about the second one where there is room.
    var title: String?
    @ViewBuilder let left: First
    @ViewBuilder let right: Second

    @State private var showsSecond = false
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .compact {
            VStack(spacing: 0) {
                Picker(L("Show"), selection: $showsSecond) {
                    Text(first).tag(false)
                    Text(second).tag(true)
                }
                .pickerStyle(.segmented)
                .padding(AmgiSpacing.md)
                if showsSecond { right } else { left }
            }
        } else {
            GeometryReader { space in
                let isWide = space.size.width > space.size.height
                let layout = isWide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    part(first) { left }
                    Divider()
                    part(title ?? second) { right }
                }
            }
        }
    }

    private func part(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .amgiFont(.captionBold)
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .padding(.vertical, AmgiSpacing.sm)
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
