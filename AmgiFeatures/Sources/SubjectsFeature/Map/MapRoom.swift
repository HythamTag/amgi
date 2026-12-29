//
//  MapRoom.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// On a map that someone arranges by hand a box can become larger: by its
/// corner, by what is written in it, or by what it shows. Then the others make
/// way, so none lies over another one.
struct MapRoom {
    /// What stays free between a box and one that made way for it.
    static let gap: CGFloat = 16

    private let old: [UUID: CGRect]
    private var now: [UUID: CGRect]
    private var firm: Set<UUID>
    private(set) var moves: [UUID: CGSize] = [:]

    /// - Parameters:
    ///   - old: where all boxes were before.
    ///   - now: where they are, some of them larger.
    ///   - middle: it holds the map together, so it always stays.
    init(from old: [UUID: CGRect], to now: [UUID: CGRect], middle: UUID) {
        self.old = old
        self.now = now
        firm = [middle]
        var queue = now.keys.filter { id in
            guard let before = old[id], let rect = now[id] else { return false }
            return rect.width > before.width + 1 || rect.height > before.height + 1
        }.sorted(by: isAbove)
        if let place = queue.firstIndex(of: middle) { queue.insert(queue.remove(at: place), at: 0) }
        var grown = Set(queue), steps = 0
        while !queue.isEmpty, steps < now.count * 6 {
            let id = queue.removeFirst()
            steps += 1
            if grown.remove(id) != nil {
                if id != middle, let way = way(for: id, from: middle) { move(id, way) }
                firm.insert(id)
            }
            for other in self.now.keys.sorted(by: isAbove) where other != id && !firm.contains(other) {
                guard let way = way(for: other, from: id) else { continue }
                move(other, way)
                if !queue.contains(other) { queue.append(other) }
            }
        }
    }

    /// Always the same order, for the same map.
    private func isAbove(_ a: UUID, _ b: UUID) -> Bool {
        guard let first = now[a], let second = now[b] else { return false }
        return (first.minY, first.minX, a.uuidString) < (second.minY, second.minX, b.uuidString)
    }

    private mutating func move(_ id: UUID, _ way: CGSize) {
        now[id] = now[id]?.offsetBy(dx: way.width, dy: way.height)
        moves[id, default: .zero].width += way.width
        moves[id, default: .zero].height += way.height
    }

    /// How a box gets out from under another one, or `nil` when it isn't. Who
    /// put one box over another wanted it so, and it stays.
    private func way(for id: UUID, from other: UUID) -> CGSize? {
        guard let rect = now[id], let over = now[other], let was = old[id], let before = old[other],
              Self.touch(rect, over), !Self.touch(was, before) else { return nil }
        let right = CGSize(width: over.maxX + Self.gap - rect.minX, height: 0), left = CGSize(width: over.minX - Self.gap - rect.maxX, height: 0)
        let down = CGSize(width: 0, height: over.maxY + Self.gap - rect.minY), up = CGSize(width: 0, height: over.minY - Self.gap - rect.maxY)
        func length(_ way: CGSize) -> CGFloat { way.width.magnitude + way.height.magnitude }
        // First to the side where it was.
        let sides = [(right, was.minX >= before.maxX - 1), (left, was.maxX <= before.minX + 1), (down, was.minY >= before.maxY - 1), (up, was.maxY <= before.minY + 1)]
        let ways = sides.filter(\.1).map(\.0).sorted { length($0) < length($1) } + sides.filter { !$0.1 }.map(\.0).sorted { length($0) < length($1) }
        let others = firm.subtracting([id, other]).compactMap { now[$0] }
        return ways.first { way in
            let place = rect.offsetBy(dx: way.width, dy: way.height)
            return !others.contains { Self.touch(place, $0) }
        } ?? ways.first
    }

    private static func touch(_ a: CGRect, _ b: CGRect) -> Bool { a.insetBy(dx: 1, dy: 1).intersects(b.insetBy(dx: 1, dy: 1)) }
}
