//
//  GroupedPage.swift
//  UI
//

public import SwiftUI
import Theme

extension View {
    /// A system grouped list in the app's theme. On a wide window the rows
    /// keep a readable width instead of stretching across the screen.
    public func groupedPage() -> some View {
        modifier(GroupedPageModifier())
    }

    /// Row background for the sections of a `groupedPage()`.
    public func groupedRows() -> some View {
        modifier(GroupedRowsModifier())
    }
}

private struct GroupedPageModifier: ViewModifier {
    @Environment(\.palette) private var palette
    @State private var width: CGFloat = 0
    private let readableWidth: CGFloat = 720

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .listStyle(.insetGrouped)
            #endif
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(palette.background)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// `nil` keeps the system's own margin.
    private var margin: CGFloat? {
        let extra = (width - readableWidth) / 2
        return extra > AmgiSpacing.xl ? extra : nil
    }
}

private struct GroupedRowsModifier: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content.listRowBackground(palette.surfaceElevated)
    }
}
