//
//  MapWallView.swift
//  SubjectsFeature
//

import AppShared
import SwiftUI
import Theme
import UI
import UIKit

/// The boxes of a map in columns: what I know, or by topic, colour or lecture.
struct MapWallView: View {
    let map: MapModel
    let folder: URL
    let sorting: MapWall.Sorting
    let onStudy: ((Set<UUID>) -> Void)?

    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    private static let width: CGFloat = 280

    var body: some View {
        let columns = MapWall.columns(of: map.map, by: sorting, known: map.known.compactMapValues(\.known))
        if columns.isEmpty {
            ContentUnavailableView {
                Label(L("No Boxes Yet"), systemImage: "rectangle.split.3x1")
            } description: {
                Text("Add boxes on the map or in the list.", bundle: .module)
            }
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: AmgiSpacing.md) {
                    ForEach(columns) { column($0, among: columns) }
                }
                .padding(.horizontal, AmgiSpacing.lg)
            }
        }
    }

    private func column(_ column: MapWall.Column, among columns: [MapWall.Column]) -> some View {
        VStack(spacing: AmgiSpacing.sm) {
            head(column)
            ScrollView {
                LazyVStack(spacing: AmgiSpacing.md) {
                    ForEach(column.boxes) { card($0, among: columns) }
                }
                // Room for the shadows.
                .padding(.horizontal, AmgiSpacing.sm)
                .padding(.bottom, AmgiSpacing.md)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: Self.width)
        .background(palette.surfaceElevated, in: .rect(cornerRadius: AmgiRadius.card))
        .dropDestination(for: String.self) { names, _ in
            let ids = names.compactMap(UUID.init(uuidString:)).filter { map.map.canPut($0, in: column.id) }
            guard !ids.isEmpty else { return false }
            map.change { map in ids.forEach { map.put($0, in: column.id) } }
            return true
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title(column.id))
    }

    private func head(_ column: MapWall.Column) -> some View {
        HStack(spacing: AmgiSpacing.sm) {
            if case .known(let known) = column.id {
                Image(systemName: known.symbol).foregroundStyle(known.tint.color(in: scheme)).accessibilityHidden(true)
            } else {
                Circle().fill(tint(column.id).color(in: scheme)).frame(width: 10, height: 10).accessibilityHidden(true)
            }
            Text(title(column.id))
                .amgiFont(.bodyEmphasis)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
            Text(column.boxes.count, format: .number)
                .amgiFont(.caption, .monospacedDigits)
                .foregroundStyle(palette.textSecondary)
            Spacer(minLength: 0)
            if let onStudy, column.boxes.contains(where: { !$0.cards.isEmpty }) {
                Button(L("Study"), systemImage: "play.fill") { onStudy(Set(column.boxes.map(\.id))) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(L("Study \(title(column.id))"))
                    .accessibilityIdentifier("map.wall.study")
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, AmgiSpacing.md)
        .padding(.top, AmgiSpacing.xs)
    }

    private func card(_ box: MapBox, among columns: [MapWall.Column]) -> some View {
        Button { map.open(box.id) } label: {
            MapBoxPicture(id: box.id, drawing: map.artist.whole(box), folder: folder, width: Self.width - 2 * AmgiSpacing.sm)
        }
        .buttonStyle(.plain)
        .draggable(box.id.uuidString)
        .overlay(alignment: .topTrailing) {
            let others = columns.map(\.id).filter { map.map.canPut(box.id, in: $0) }
            if !others.isEmpty {
                MoreMenu(for: box.shownName) {
                    Section(L("Move To")) {
                        ForEach(others, id: \.self) { other in
                            Button(title(other)) { map.change { $0.put(box.id, in: other) } }
                        }
                    }
                }
            }
        }
    }

    // MARK: Names

    private func title(_ kind: MapWall.Column.Kind) -> String {
        switch kind {
        case .known(let known): return known.label
        case .noCards: return L("No Cards Yet")
        case .topic(let id): return map.map[id]?.shownName ?? ""
        case .colour(let tint): return tint.label
        case .lecture(let name): return name
        case .noLecture: return L("No Slide")
        }
    }

    private func tint(_ kind: MapWall.Column.Kind) -> FolderTint {
        switch kind {
        case .topic(let id): map.map.tint(of: id)
        case .colour(let tint): tint
        case .lecture: .blue
        case .known, .noCards, .noLecture: .gray
        }
    }
}

/// One box as on the map, as wide as its column.
struct MapBoxPicture: UIViewRepresentable {
    let id: UUID
    let drawing: MapBoxDrawing
    let folder: URL
    let width: CGFloat

    private var scale: CGFloat { width / drawing.size.size.width }

    func makeUIView(context: Context) -> MapBoxHolder { MapBoxHolder(id: id, folder: folder) }

    func updateUIView(_ view: MapBoxHolder, context: Context) {
        view.box.place(in: drawing.rect, scale: scale)
        view.box.show(drawing, scale: scale, atOnce: false)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MapBoxHolder, context: Context) -> CGSize? {
        CGSize(width: width, height: drawing.size.size.height * scale)
    }
}

/// SwiftUI places the holder, so that the box keeps its room for the shadow.
final class MapBoxHolder: UIView {
    let box: MapBoxView

    init(id: UUID, folder: URL) {
        box = MapBoxView(id: id, folder: folder)
        super.init(frame: .zero)
        addSubview(box)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
