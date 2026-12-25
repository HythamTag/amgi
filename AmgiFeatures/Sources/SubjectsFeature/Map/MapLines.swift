//
//  MapLines.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// Three ways to look at the same boxes.
enum MapStyle: String, CaseIterable, Identifiable, Sendable {
    case map, list, wall

    var id: Self { self }
}

/// Which lines of a list are there.
enum MapFilter: String, CaseIterable, Identifiable, Sendable {
    case all, missed, new, noCards

    var id: Self { self }

    func fits(_ box: MapBox, _ known: MapKnown?) -> Bool {
        switch self {
        case .all: true
        case .missed: known == .missed
        case .new: known == .new
        case .noCards: box.cards.isEmpty && box.parent != nil
        }
    }
}

/// A map as a list: each line is a box, and what is further to the right is
/// below it.
extension MindMap {
    private func sibling(of id: UUID, _ step: Int) -> MapBox? {
        guard let parent = self[id]?.parent else { return nil }
        let all = children(of: parent)
        guard let place = all.firstIndex(where: { $0.id == id }), all.indices.contains(place + step) else { return nil }
        return all[place + step]
    }

    /// The new line comes right after another one, so below an open box it is
    /// the first of its branch.
    @discardableResult
    mutating func addLine(after id: UUID) -> UUID {
        let isOpen = self[id]?.isFolded == false && !children(of: id).isEmpty
        guard self[id]?.parent != nil, !isOpen else { return add(MapBox(title: ""), under: id, at: 0) }
        return add(MapBox(title: ""), beside: id)
    }

    /// Only below another line can it go further to the right.
    func canIndent(_ id: UUID) -> Bool { sibling(of: id, -1) != nil }

    mutating func indent(_ id: UUID) {
        if let above = sibling(of: id, -1) { move([id], under: above.id) }
    }

    func canOutdent(_ id: UUID) -> Bool { self[id]?.parent.flatMap { self[$0]?.parent } != nil }

    /// It comes right after the box it was below.
    mutating func outdent(_ id: UUID) {
        guard let parent = self[id]?.parent, let above = self[parent]?.parent else { return }
        move([id], under: above, before: sibling(of: parent, 1)?.id)
    }

    func canStep(_ id: UUID, _ step: Int) -> Bool { sibling(of: id, step) != nil }

    /// One place up or down among the boxes of its parent.
    mutating func step(_ id: UUID, _ step: Int) {
        guard let parent = self[id]?.parent, sibling(of: id, step) != nil else { return }
        move([id], under: parent, before: sibling(of: id, step < 0 ? -1 : 2)?.id)
    }

    /// A line was dragged. It takes the level of the lines around it.
    /// - Parameter place: among `rows()`, counted while it is still there.
    mutating func drag(_ id: UUID, to place: Int) {
        let rows = rows(), moved = Set(branch(of: id).map(\.id))
        // Dropped where it was, it keeps its level.
        guard let old = rows.firstIndex(where: { $0.box.id == id }), place != old, place != old + 1 else { return }
        guard let above = rows.prefix(place).last(where: { !moved.contains($0.box.id) }) else { return }
        let below = rows.dropFirst(place).first { !moved.contains($0.box.id) }
        if above.box.parent == nil || (below?.level ?? 0) > above.level {
            move([id], under: above.box.id, before: children(of: above.box.id).first { !moved.contains($0.id) }?.id)
        } else if let parent = above.box.parent {
            let after = children(of: parent).drop { $0.id != above.box.id }.dropFirst()
            move([id], under: parent, before: after.first { !moved.contains($0.id) }?.id)
        }
    }
}
