//
//  PartPicker.swift
//  AppShared
//

package import SwiftUI
import Theme

extension View {
    /// The switch between the parts of one page, at its top.
    package func partPicker<Part: Hashable>(
        _ selection: Binding<Part>, options: [Part], title: @escaping (Part) -> String
    ) -> some View {
        modifier(PartPicker(selection: selection, options: options, title: title))
    }
}

private struct PartPicker<Part: Hashable>: ViewModifier {
    @Binding var selection: Part
    let options: [Part]
    let title: (Part) -> String

    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker(L("Show"), selection: $selection) {
                    ForEach(options, id: \.self) { Text(title($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: CGFloat(options.count) * 140)
                .padding(.horizontal, AmgiSpacing.lg)
                .padding(.vertical, AmgiSpacing.sm)
                .frame(maxWidth: .infinity)
                .background(palette.background)
                .accessibilityIdentifier("page.part")
            }
            .background(palette.background)
    }
}
