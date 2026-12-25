//
//  MapPanels.swift
//  SubjectsFeature
//

import SwiftUI
import Theme
import UI

/// The colour of a box and of everything below it.
struct MapColourPanel: View {
    let map: MapModel

    @Environment(\.palette) private var palette

    /// `nil` when they have more than one.
    private var chosen: FolderTint? {
        let tints = Set(map.chosen.map(map.map.tint))
        return tints.count == 1 ? tints.first : nil
    }

    private var canFollow: Bool { map.chosen.contains { map.map[$0]?.colourName != nil && map.map[$0]?.parent != map.map.middle.id } }

    var body: some View {
        VStack(spacing: AmgiSpacing.md) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(48), spacing: 0), count: 4), spacing: 0) {
                ForEach(FolderTint.allCases) { tint in
                    TintButton(tint: tint, chosen: Binding(get: { chosen?.rawValue ?? "" }, set: { map.setColour(FolderTint(rawValue: $0)) }))
                }
            }
            .fixedSize()
            if canFollow {
                Button(L("Same as the Box Above")) { map.setColour(nil) }
                    .frame(minHeight: 44)
            }
            Text("Everything below it gets the colour too.", bundle: .module)
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(AmgiSpacing.lg)
        .presentationCompactAdaptation(.popover)
    }
}

/// How the branches stand: of the whole map, or below one box.
struct MapShapePanel: View {
    let map: MapModel

    @Environment(\.palette) private var palette

    /// `nil` for the whole map.
    private var box: MapBox? { map.one.flatMap { $0.id == map.map.middle.id ? nil : $0 } }

    private var chosen: MapShape { box.map { map.map.shape(below: $0.id) } ?? map.map.shape(below: map.map.middle.id) }

    private var shapes: [MapShape] { MapShape.allCases.filter { box == nil || !$0.isOnlyForTheMiddle } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                Text(box == nil ? L("Shape of the Map") : L("Shape of This Branch"))
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: AmgiSpacing.sm), count: 4), spacing: AmgiSpacing.sm) {
                    ForEach(shapes) { shape in
                        Button { map.setShape(shape, below: box?.id) } label: { tile(shape) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(shape.label)
                            .accessibilityAddTraits(shape == chosen ? .isSelected : [])
                            .accessibilityIdentifier("map.shape.\(shape.rawValue)")
                    }
                }
                .fixedSize()
                if let box, box.shape != nil {
                    Button(L("As in the Rest of the Map")) { map.setShape(nil, below: box.id) }
                        .frame(minHeight: 44)
                }
                Divider()
                Toggle(isOn: Binding(get: { map.map.isTidy }, set: { map.setTidy($0) })) {
                    VStack(alignment: .leading, spacing: AmgiSpacing.xxs) {
                        Text("Tidy up by itself", bundle: .module).foregroundStyle(palette.textPrimary)
                        Text(map.map.isTidy
                            ? L("New boxes push the others aside.")
                            : L("Every box stays where you put it."))
                            .amgiFont(.caption)
                            .foregroundStyle(palette.textSecondary)
                    }
                }
                .frame(width: 84 * 4 + AmgiSpacing.sm * 3)
                .accessibilityIdentifier("map.tidy")
            }
            .padding(AmgiSpacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.medium, .large])
    }

    private func tile(_ shape: MapShape) -> some View {
        VStack(spacing: AmgiSpacing.xs) {
            MapShapePicture(shape: shape, colour: shape == chosen ? palette.accent : palette.textSecondary)
                .frame(height: 46)
            Text(shape.label)
                .amgiFont(.micro)
                .foregroundStyle(shape == chosen ? palette.accent : palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(AmgiSpacing.xs)
        .frame(width: 84, height: 78)
        .background(shape == chosen ? palette.accent.opacity(0.14) : palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.small))
        .contentShape(.rect)
    }
}

extension MapShape {
    var label: String {
        switch self {
        case .right: L("To the Right")
        case .bothSides: L("Both Sides")
        case .down: L("Down")
        case .list: L("List")
        case .timeLine: L("Time Line")
        case .frame: L("Boxes in a Box")
        case .table: L("Table")
        case .star: L("Star")
        }
    }
}

/// A tiny map with this shape, made by the same rules as a real one.
private struct MapShapePicture: View {
    let shape: MapShape
    let colour: Color

    private static let plans: [MapShape: MapPlan] = Dictionary(uniqueKeysWithValues: MapShape.allCases.map { shape in
        var map = MindMap(title: "", center: .zero)
        map.shape = shape
        let size = MapSize(size: CGSize(width: 130, height: 50), head: 50)
        let count = shape == .table ? 2 : 4
        for _ in 0..<count {
            let id = map.add(MapBox(title: ""), under: map.middle.id)
            if shape == .table { map.add(MapBox(title: ""), under: id) }
        }
        return (shape, MapPlan(map, sizes: Dictionary(uniqueKeysWithValues: map.boxes.map { ($0.id, size) })))
    })

    var body: some View {
        Canvas { context, size in
            guard let plan = Self.plans[shape], let all = plan.bounds else { return }
            let scale = min(size.width / all.width, size.height / all.height)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -all.midX, y: -all.midY)
            for branch in plan.branches {
                var path = Path()
                path.addLines(branch.points)
                context.stroke(path, with: .color(colour.opacity(0.6)), lineWidth: 1.2 / scale)
            }
            for rule in plan.rules {
                var path = Path()
                path.addLines(rule)
                context.stroke(path, with: .color(colour.opacity(0.4)), lineWidth: 1 / scale)
            }
            for rect in plan.rects.values {
                context.fill(Path(roundedRect: rect, cornerRadius: MapBoxDrawing.corner), with: .color(colour.opacity(0.75)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// What the map shows. Nothing of it changes what is in the boxes.
struct MapLookPanel: View {
    let map: MapModel
    let onPaper: () -> Void

    @Environment(\.palette) private var palette

    private func look(_ part: WritableKeyPath<MapLook, Bool>) -> Binding<Bool> {
        Binding(get: { map.map.look[keyPath: part] }, set: { new in map.change { $0.look[keyPath: part] = new } })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AmgiSpacing.md) {
                Text("What I See", bundle: .module)
                    .amgiFont(.bodyEmphasis)
                    .foregroundStyle(palette.textPrimary)
                Toggle(L("Lines between boxes"), isOn: look(\.showsLines))
                Toggle(L("Page and card numbers"), isOn: look(\.showsNumbers))
                Toggle(L("Only the names"), isOn: Binding(
                    get: { map.map.look.onlyTitles }, set: { new in map.change { $0.setOnlyTitles(new) } }
                ))
                Divider()
                caption(L("Colour shows"))
                Picker(L("Colour shows"), selection: Binding(
                    get: { map.map.look.colours }, set: { new in map.change { $0.look.colours = new } }
                )) {
                    Text("My Colours", bundle: .module).tag(MapLook.Colours.mine)
                    Text("What I Know", bundle: .module).tag(MapLook.Colours.known)
                }
                .pickerStyle(.segmented)
                if map.map.look.colours == .known { MapKnownKey() }
                if map.map.levels > 1 {
                    caption(L("Open down to"))
                    MapLevels(map: map)
                }
                Divider()
                Button(L("Paper…"), systemImage: "squareshape.split.3x3", action: onPaper)
                    .frame(minHeight: 44)
            }
            .foregroundStyle(palette.textPrimary)
            .frame(width: 320)
            .padding(AmgiSpacing.lg)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.medium, .large])
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .amgiFont(.captionBold)
            .foregroundStyle(palette.textSecondary)
    }
}

/// What the four colours mean.
struct MapKnownKey: View {
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: AmgiSpacing.xs) {
            ForEach(MapKnown.allCases, id: \.self) { known in
                Label {
                    Text(known.label).foregroundStyle(palette.textPrimary)
                } icon: {
                    Image(systemName: known.symbol).foregroundStyle(known.tint.color(in: scheme))
                }
                .amgiFont(.caption)
            }
        }
    }
}

/// Folds everything below a level.
struct MapLevels: View {
    let map: MapModel

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: AmgiSpacing.sm) {
            // More than four would be too much to choose from.
            ForEach(1..<max(min(map.map.levels, 5), 1), id: \.self) { level in
                button(L("Level \(level)"), level)
            }
            button(L("All"), map.map.levels)
        }
    }

    private func button(_ title: String, _ level: Int) -> some View {
        Button { map.change { $0.fold(to: level) } } label: {
            Text(title)
                .amgiFont(.caption)
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal, AmgiSpacing.md)
                .frame(minHeight: 44)
                .background(palette.surfaceElevated, in: .capsule)
        }
        .buttonStyle(.plain)
    }
}
