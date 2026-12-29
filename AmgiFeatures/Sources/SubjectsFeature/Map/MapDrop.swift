//
//  MapDrop.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// Where a dragged box would go.
enum MapDrop: Equatable, Sendable {
    /// On another box: below it, into it, or only a line between them.
    case onto(UUID)
    case before(UUID)
    case after(UUID)

    var box: UUID {
        switch self {
        case .onto(let id), .before(let id), .after(let id): id
        }
    }

    /// Farther away from all others it goes back to where it was.
    static let reach: CGFloat = 260

    static func at(_ point: CGPoint, on map: MindMap, _ plan: MapPlan, dragging ids: Set<UUID>) -> MapDrop? {
        let gone = Set(map.tops(of: ids).flatMap { map.branch(of: $0.id) }.map(\.id))
        let near = plan.rects.lazy
            .filter { !gone.contains($0.key) }
            .map { (id: $0.key, rect: $0.value, distance: $0.value.distance(to: point)) }
            .min { ($0.distance, $0.id.uuidString) < ($1.distance, $1.id.uuidString) }
        guard let near, near.distance <= reach else { return nil }
        guard near.distance > 0, let parent = map[near.id]?.parent else { return .onto(near.id) }
        switch map.shape(below: parent) {
        case .right, .bothSides, .star:
            // Beside the last box of a branch is where its first child stands.
            let isRight = near.rect.midX >= (plan.rects[parent]?.midX ?? 0)
            let isBeside = isRight ? point.x > near.rect.maxX : point.x < near.rect.minX
            let isLevel = point.y > near.rect.minY && point.y < near.rect.maxY
            if isBeside, isLevel { return .onto(near.id) }
            return point.y < near.rect.midY ? .before(near.id) : .after(near.id)
        case .list, .table:
            return point.y < near.rect.midY ? .before(near.id) : .after(near.id)
        case .down, .timeLine, .frame:
            return point.x < near.rect.midX ? .before(near.id) : .after(near.id)
        }
    }
}

extension CGRect {
    /// 0 for a point inside.
    func distance(to point: CGPoint) -> CGFloat {
        hypot(max(minX - point.x, 0, point.x - maxX), max(minY - point.y, 0, point.y - maxY))
    }

    /// 0 when they touch.
    func distance(to other: CGRect) -> CGFloat {
        hypot(max(minX - other.maxX, 0, other.minX - maxX), max(minY - other.maxY, 0, other.minY - maxY))
    }
}

extension MindMap {
    /// - Parameter ids: what was dragged there.
    mutating func drop(_ ids: Set<UUID>, _ drop: MapDrop) {
        switch drop {
        case .onto(let id): move(ids, under: id)
        case .before(let id):
            guard let parent = self[id]?.parent else { return }
            move(ids, under: parent, before: id)
        case .after(let id):
            guard let parent = self[id]?.parent else { return }
            let children = children(of: parent).map(\.id)
            let behind = children.drop { $0 != id }.dropFirst().first { !ids.contains($0) }
            move(ids, under: parent, before: behind)
        }
    }

    /// Off the tidy order: each box stays where it is now.
    mutating func keepPlaces(_ plan: MapPlan) {
        isTidy = false
        var all = boxes
        for number in all.indices.dropFirst() {
            guard let rect = plan.rects[all[number].id] else { continue }
            all[number].place = CGPoint(x: rect.midX - center.x, y: rect.midY - center.y)
        }
        setBoxes(all)
    }

    /// The order stays as someone sees it now.
    mutating func tidyUp() {
        isTidy = true
        func along(_ box: MapBox) -> CGFloat? {
            guard let parent = box.parent else { return nil }
            let look = shape(below: parent)
            return look == .down || look == .timeLine ? box.place?.x : box.place?.y
        }
        var all = boxes
        if all.dropFirst().allSatisfy({ $0.place != nil }) {
            let places: [CGFloat] = all.map { along($0) ?? -.infinity }
            let order = all.indices.sorted { places[$0] == places[$1] ? $0 < $1 : places[$0] < places[$1] }
            all = order.map { all[$0] }
        }
        for number in all.indices {
            all[number].place = nil
            // What is written by hand still needs the room.
            if all[number].isSized != true, !all[number].title.isEmpty || !all[number].parts.isEmpty { all[number].room = nil }
            all[number].isLoose = nil
        }
        setBoxes(all)
    }

    /// Each box on its own way, with what is folded away in it.
    mutating func shift(_ moves: [UUID: CGSize], _ plan: MapPlan) {
        var all = boxes
        for number in all.indices {
            guard let move = plan.shown(all[number].id, in: self).flatMap({ moves[$0] }) else { continue }
            all[number].place?.x += move.width
            all[number].place?.y += move.height
        }
        setBoxes(all)
    }

    /// With everything below them. The middle takes the whole map along.
    mutating func shift(_ ids: Set<UUID>, by move: CGSize) {
        if ids.contains(middle.id) {
            center.x += move.width
            center.y += move.height
            return
        }
        let moved = Set(tops(of: ids).flatMap { branch(of: $0.id) }.map(\.id))
        var all = boxes
        for number in all.indices where moved.contains(all[number].id) {
            all[number].place?.x += move.width
            all[number].place?.y += move.height
        }
        setBoxes(all)
    }
}

/// What is written or lies beside a box belongs to it, without anyone saying
/// so: it moves with the box, and it is out of sight when the box is.
enum MapNeighbours {
    /// Farther away from all boxes it belongs to the paper.
    static let reach: CGFloat = 320
    /// Closer than this, two strokes are one word.
    private static let word: CGFloat = 22

    /// The box of each thing. Things that nearly touch belong together, so
    /// that a word is never torn apart.
    static func owners(of things: [CGRect], boxes: [UUID: CGRect]) -> [UUID?] {
        guard !boxes.isEmpty else { return things.map { _ in nil } }
        var group = Array(things.indices)
        func head(_ number: Int) -> Int {
            var number = number
            while group[number] != number {
                group[number] = group[group[number]]
                number = group[number]
            }
            return number
        }
        let order = things.indices.sorted { things[$0].minX < things[$1].minX }
        var open: [Int] = []
        for number in order {
            open.removeAll { things[$0].maxX + word < things[number].minX }
            for other in open where things[other].distance(to: things[number]) <= word { group[head(number)] = head(other) }
            open.append(number)
        }
        let known = boxes.map { (id: $0.key, rect: $0.value) }.sorted { $0.id.uuidString < $1.id.uuidString }
        var owners: [Int: UUID?] = [:]
        for (head, members) in Dictionary(grouping: things.indices, by: head) {
            let whole = members.dropFirst().reduce(things[members[0]]) { $0.union(things[$1]) }
            let ranked = known.map { box in
                (id: box.id, distance: members.map { box.rect.distance(to: things[$0]) }.min() ?? .infinity, shared: box.rect.shared(with: whole))
            }
            let best = ranked.min { ($0.distance, -$0.shared) < ($1.distance, -$1.shared) }
            owners[head] = best.flatMap { $0.distance <= reach ? $0.id : nil }
        }
        return things.indices.map { owners[head($0)] ?? nil }
    }
}

private extension CGRect {
    func shared(with other: CGRect) -> CGFloat {
        let part = intersection(other)
        return part.isNull ? 0 : part.width * part.height
    }
}
