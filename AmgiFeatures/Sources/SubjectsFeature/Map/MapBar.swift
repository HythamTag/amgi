//
//  MapBar.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI

/// A test, in the place of the pens. What can be done with a box is in the
/// menu beside it.
struct MapBar: View {
    let model: DocumentModel
    let map: MapModel
    let onTomorrow: (([Int64]) -> Void)?

    var body: some View {
        Group {
            if map.test != nil {
                MapTestBar(map: map, onDraw: drawFromMemory, onTomorrow: onTomorrow)
            }
        }
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.bottom, AmgiSpacing.md)
    }

    private func drawFromMemory() {
        do { map.memory = try MemoryMap(of: model) } catch { model.saveError = error.localizedDescription }
    }
}

private struct MapBarLabel: View {
    let title: String
    let symbol: String

    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(spacing: AmgiSpacing.xxs) {
            Image(systemName: symbol)
                .amgiFont(.body)
                .frame(height: 22)
            Text(title)
                .amgiFont(.micro)
                .fixedSize()
        }
        .foregroundStyle(palette.textPrimary)
        .opacity(isEnabled ? 1 : 0.4)
        .padding(.horizontal, AmgiSpacing.sm)
        .frame(minWidth: 58, minHeight: 56)
        .contentShape(.rect)
    }
}

struct MapBarButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { MapBarLabel(title: title, symbol: symbol) }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(title)
    }
}
