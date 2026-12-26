//
//  GroupedPage.swift
//  UI
//

public import SwiftUI
import Theme

extension View {
    /// A system grouped list in the app's theme. On a wide window the rows
    /// keep a readable width instead of stretching across the screen.
    ///
    /// Below a large title the rows begin where the title does:
    /// `groupedPage(isLeading: true)`.
    public func groupedPage(isLeading: Bool = false) -> some View {
        modifier(GroupedPageModifier(isLeading: isLeading))
    }

    /// Row background for the sections of a `groupedPage()`.
    public func groupedRows() -> some View {
        modifier(GroupedRowsModifier())
    }
}

private struct GroupedPageModifier: ViewModifier {
    let isLeading: Bool
    @Environment(\.palette) private var palette
    @State private var width: CGFloat = 0
    private let readableWidth: CGFloat = 720

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .contentMargins(.leading, margins?.leading, for: .scrollContent)
            .contentMargins(.trailing, margins?.trailing, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// `nil` keeps the system's own margin.
    private var margins: (leading: CGFloat, trailing: CGFloat)? {
        let extra = width - readableWidth
        guard extra > 2 * AmgiSpacing.xl else { return nil }
        return isLeading ? (AmgiSpacing.xl, extra - AmgiSpacing.xl) : (extra / 2, extra / 2)
    }
}

private struct GroupedRowsModifier: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content.listRowBackground(palette.surfaceElevated)
    }
}
