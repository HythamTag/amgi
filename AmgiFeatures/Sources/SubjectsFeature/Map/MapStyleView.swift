//
//  MapStyleView.swift
//  SubjectsFeature
//

import AnkiKit
import AppShared
import SwiftUI
import Theme
import UI

/// The boxes of a map as a list or on a wall, in place of the paper.
struct MapStyleView: View {
    let model: DocumentModel
    @Bindable var map: MapModel
    /// `nil` where a round of cards can't start.
    let onStudy: ((Set<UUID>) -> Void)?

    @AppStorage("subjects.map.wall") private var sorting = MapWall.Sorting.known
    @State private var filter = MapFilter.all
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            bar
            if map.style == .list {
                MapListView(map: map, filter: filter)
            } else {
                MapWallView(map: map, folder: model.folder.url, sorting: sorting, onStudy: onStudy)
            }
        }
        .background(palette.background)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: AmgiSpacing.md) {
                FeedbackToast(feedback: map.note, onUndo: { map.undo() }, onDismiss: { map.note = nil })
                if map.style == .list { MapListBar(map: map) }
            }
            .padding(.bottom, AmgiSpacing.md)
            .animation(AmgiMotion.momentum, value: map.note)
        }
    }

    private var bar: some View {
        HStack(spacing: AmgiSpacing.md) {
            MapStylePicker(map: map)
                .pickerStyle(.segmented)
                .fixedSize()
            Spacer(minLength: 0)
            Group {
                if map.style == .list {
                    Picker(L("Show"), selection: $filter) {
                        ForEach(MapFilter.allCases) { Text($0.label).tag($0) }
                    }
                    .accessibilityIdentifier("map.list.filter")
                } else {
                    Picker(L("Columns"), selection: $sorting) {
                        ForEach(MapWall.Sorting.allCases) { Text($0.label).tag($0) }
                    }
                    .accessibilityIdentifier("map.wall.columns")
                }
            }
            .pickerStyle(.menu)
        }
        .padding(.horizontal, AmgiSpacing.lg)
        .padding(.vertical, AmgiSpacing.sm)
    }
}

/// In the menu of the map too.
struct MapStylePicker: View {
    let map: MapModel

    var body: some View {
        Picker(L("Show as"), selection: Binding(get: { map.style }, set: { map.setStyle($0) })) {
            Text("Map", bundle: .module).tag(MapStyle.map)
            Text("List", bundle: .module).tag(MapStyle.list)
            Text("Wall", bundle: .module).tag(MapStyle.wall)
        }
        .accessibilityIdentifier("map.style")
    }
}

extension MapFilter {
    var label: String {
        switch self {
        case .all: L("All Boxes")
        case .missed: L("Often Missed")
        case .new: L("Not Started")
        case .noCards: L("Without Cards")
        }
    }
}

extension MapWall.Sorting {
    var label: String {
        switch self {
        case .known: L("What I Know")
        case .topic: L("Topic")
        case .colour: L("Colour")
        case .lecture: L("Lecture")
        }
    }
}
