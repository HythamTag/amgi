//
//  MapWall.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// How well someone knows the cards of a box.
enum MapKnown: String, CaseIterable, Hashable, Sendable { case missed, learning, safe, new }

/// The boxes of a map in columns.
enum MapWall {
    enum Sorting: String, CaseIterable, Identifiable, Sendable {
        case known, topic, colour, lecture

        var id: Self { self }
    }

    struct Column: Identifiable, Equatable, Sendable {
        enum Kind: Hashable, Sendable {
            case known(MapKnown), noCards
            /// The box next to the middle.
            case topic(UUID)
            case colour(FolderTint)
            case lecture(String), noLecture
        }

        let id: Kind
        var boxes: [MapBox]
    }

    /// Boxes stay in reading order, and there is no empty column.
    static func columns(of map: MindMap, by sorting: Sorting, known: [UUID: MapKnown]) -> [Column] {
        let boxes = map.rows(all: true).map(\.box).filter { $0.parent != nil }
        switch sorting {
        case .known:
            let groups = Dictionary(grouping: boxes) { known[$0.id] }
            return MapKnown.allCases.compactMap { kind in groups[kind].map { Column(id: .known(kind), boxes: $0) } }
                + (groups[nil].map { [Column(id: .noCards, boxes: $0)] } ?? [])
        case .topic:
            return map.children(of: map.middle.id).map { Column(id: .topic($0.id), boxes: map.branch(of: $0.id)) }
        case .colour:
            let groups = Dictionary(grouping: boxes) { map.tint(of: $0.id) }
            return FolderTint.allCases.compactMap { tint in groups[tint].map { Column(id: .colour(tint), boxes: $0) } }
        case .lecture:
            var names: [String] = []
            for name in boxes.compactMap({ $0.slide?.name }) where !names.contains(name) { names.append(name) }
            let none = boxes.filter { $0.slide == nil }
            return names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
                Column(id: .lecture(name), boxes: boxes.filter { $0.slide?.name == name })
            } + (none.isEmpty ? [] : [Column(id: .noLecture, boxes: none)])
        }
    }
}

extension MindMap {
    /// Only where a column says something that can be changed by hand.
    func canPut(_ id: UUID, in column: MapWall.Column.Kind) -> Bool {
        switch column {
        case .topic(let head): canMove([id], under: head) && self[id]?.parent != head
        case .colour(let tint): self[id]?.parent != nil && self.tint(of: id) != tint
        case .known, .noCards, .lecture, .noLecture: false
        }
    }

    mutating func put(_ id: UUID, in column: MapWall.Column.Kind) {
        guard canPut(id, in: column) else { return }
        switch column {
        case .topic(let head): move([id], under: head)
        case .colour(let tint): change(id) { $0.colourName = tint.rawValue }
        case .known, .noCards, .lecture, .noLecture: break
        }
    }
}
