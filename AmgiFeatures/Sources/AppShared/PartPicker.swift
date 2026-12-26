//
//  PartPicker.swift
//  AppShared
//

package import SwiftUI
import Theme

extension View {
    /// The switch between the parts of one page: in the middle of its bar, on
    /// iPhone below the bar.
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
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if sizeClass == .compact {
                    picker
                        .padding(.horizontal, AmgiSpacing.lg)
                        .padding(.vertical, AmgiSpacing.sm)
                        .frame(maxWidth: .infinity)
                        // Any higher, and it would cover the title.
                        .background(palette.background, ignoresSafeAreaEdges: .horizontal)
                }
            }
            .toolbar {
                if sizeClass != .compact {
                    ToolbarItem(placement: .principal) { picker.fixedSize() }
                }
            }
            .toolbarTitleDisplayMode(sizeClass == .compact ? .inline : .automatic)
            .background(palette.background)
    }

    private var picker: some View {
        Picker(L("Show"), selection: $selection) {
            ForEach(options, id: \.self) { Text(title($0)).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("page.part")
    }
}
