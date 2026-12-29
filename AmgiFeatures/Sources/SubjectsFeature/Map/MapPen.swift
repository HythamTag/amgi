//
//  MapPen.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting

/// What the pen means on a map: a rough rectangle is a box, and a line that
/// begins at a box leads to another one. Everything else is writing.
struct MapPen {
    enum Meaning: Equatable {
        case writing
        /// Drawn with the last `lines` lines of the pen.
        case box(CGRect, lines: Int)
        case line(from: UUID, to: UUID)
        /// It ends on empty paper: a new box goes there.
        case branch(from: UUID, end: CGPoint)
        /// Drawn around whole boxes: someone chooses them.
        case choice(Set<UUID>, lines: Int)
    }

    /// What a line would do if it ended now.
    enum Hint: Equatable {
        case boxes(Set<UUID>)
        case newBox(CGRect)
    }

    /// A rectangle can be drawn with one line for each side.
    static let mostLines = 4

    let boxes: [UUID: CGRect]
    /// Points on the screen for one on the paper. A hand is as steady on a
    /// small map as on a large one.
    let scale: CGFloat
    /// Nothing is in them yet, so a box drawn over them takes their place.
    var empty: Set<UUID> = []

    /// - Parameter lines: the last ones of the pen, the newest at the end, with
    ///   points close to each other.
    func meaning(of lines: [[CGPoint]]) -> Meaning {
        guard scale > 0, let newest = lines.last, newest.count > 1 else { return .writing }
        for count in 1...max(min(lines.count, Self.mostLines), 1) {
            guard let rect = box(Array(lines.suffix(count))) else { continue }
            let around = boxes(within: rect)
            return !around.isEmpty ? .choice(around, lines: count) : isFree(rect) ? .box(rect, lines: count) : .writing
        }
        return connection(newest)
    }

    func hint(for line: [CGPoint]) -> Hint? {
        switch meaning(of: [line]) {
        case .writing: nil
        case .box(let rect, _): .newBox(rect)
        case .line(_, let to): .boxes([to])
        case .branch(let from, let end): .newBox(place(from: from, end: end))
        case .choice(let ids, _): .boxes(ids)
        }
    }

    // MARK: Boxes

    private func box(_ lines: [[CGPoint]]) -> CGRect? {
        let points = lines.flatMap(\.self), rect = Self.around(points)
        guard rect.width * scale >= 70, rect.height * scale >= 34 else { return nil }
        return isRectangle(points, rect) || (lines.count == 1 && isLoop(points, rect)) ? rect : nil
    }

    /// The new line begins or ends where an earlier one does, like the next
    /// side of a rectangle.
    func isNextSide(_ line: [CGPoint], after before: [[CGPoint]]) -> Bool {
        let ends = before.flatMap { [$0.first, $0.last].compactMap(\.self) }
        return [line.first, line.last].compactMap(\.self).contains { end in ends.contains { Self.distance($0, end) * scale <= 40 } }
    }

    /// All of it is close to the four sides, and no side has a large hole.
    private func isRectangle(_ points: [CGPoint], _ rect: CGRect) -> Bool {
        let near = min(max(min(rect.width, rect.height) * 0.18, 7 / scale), 36 / scale), parts = 10
        var close = 0, sides = Array(repeating: Set<Int>(), count: 4)
        for point in points {
            let across = min(Int((point.x - rect.minX) / rect.width * CGFloat(parts)), parts - 1)
            let down = min(Int((point.y - rect.minY) / rect.height * CGFloat(parts)), parts - 1)
            var isClose = false
            for (side, (distance, part)) in [
                (point.y - rect.minY, across), (rect.maxY - point.y, across), (point.x - rect.minX, down), (rect.maxX - point.x, down),
            ].enumerated() where distance <= near {
                sides[side].insert(part)
                isClose = true
            }
            if isClose { close += 1 }
        }
        return close * 100 >= points.count * 86 && sides.allSatisfy { $0.count >= 7 } && sides.reduce(0) { $0 + $1.count } >= 34
    }

    /// One round line that comes back to where it began.
    private func isLoop(_ points: [CGPoint], _ rect: CGRect) -> Bool {
        guard let first = points.first, let last = points.last, Self.distance(first, last) <= max(rect.width, rect.height) * 0.3 else { return false }
        var area: CGFloat = 0, before = last
        for point in points {
            area += before.x * point.y - point.x * before.y
            before = point
        }
        area = abs(area) / 2
        let length = Self.length(points), round = 2 * (rect.width + rect.height)
        return area >= rect.width * rect.height * 0.62 && length >= round * 0.7 && length <= round * 1.4
    }

    /// In a box a rectangle is a part of the writing, such as around a result.
    private func isFree(_ rect: CGRect) -> Bool {
        boxes.filter { !empty.contains($0.key) }.values.allSatisfy { box in
            let common = box.intersection(rect)
            guard !common.isNull else { return true }
            return common.width * common.height < min(box.width * box.height, rect.width * rect.height) * 0.3
        }
    }

    /// The ones that lie in it as a whole. Around empty boxes alone it takes
    /// their place.
    private func boxes(within rect: CGRect) -> Set<UUID> {
        let inside = boxes.filter { Self.common($0.value, rect) >= $0.value.width * $0.value.height * 0.85 }
        return inside.keys.allSatisfy(empty.contains) ? [] : Set(inside.keys)
    }

    /// The empty box that this rectangle was drawn over.
    func replaced(by rect: CGRect) -> UUID? {
        empty.filter { boxes[$0]?.intersects(rect) == true }.max { Self.common(boxes[$0], rect) < Self.common(boxes[$1], rect) }
    }

    private static func common(_ box: CGRect?, _ rect: CGRect) -> CGFloat {
        guard let common = box?.intersection(rect), !common.isNull else { return 0 }
        return common.width * common.height
    }

    // MARK: Lines

    private func connection(_ points: [CGPoint]) -> Meaning {
        guard let start = points.first else { return .writing }
        // Behind its tip an arrow goes back a little.
        let tip = points.indices.max { Self.distance(start, points[$0]) < Self.distance(start, points[$1]) } ?? 0
        let end = points[tip], away = Self.distance(start, end), way = Self.length(Array(points[...tip])), head = Self.length(Array(points[tip...]))
        guard away * scale >= 40, way <= away * 1.35, head <= max(away * 0.6, 80 / scale) else { return .writing }
        guard let from = nearest(to: start, within: 12 / scale), Self.depth(of: start, in: from.rect) <= 40 / scale else { return .writing }
        if let to = nearest(to: end, within: 24 / scale), to.id != from.id { return .line(from: from.id, to: to.id) }
        guard away * scale >= 64, Self.distance(from.rect, end) * scale >= 48 else { return .writing }
        return .branch(from: from.id, end: end)
    }

    /// The small lines at the end of an arrow say nothing more.
    func isHead(_ points: [CGPoint], ofLineTo end: CGPoint) -> Bool {
        let rect = Self.around(points)
        return max(rect.width, rect.height) * scale <= 48 && Self.distance(rect, end) * scale <= 24
    }

    private func nearest(to point: CGPoint, within reach: CGFloat) -> (id: UUID, rect: CGRect)? {
        let all = boxes.map { (id: $0.key, rect: $0.value, distance: Self.distance($0.value, point)) }.filter { $0.distance <= reach }
        // Of two on each other, the smaller one is on top.
        return all.min { ($0.distance, $0.rect.width * $0.rect.height) < ($1.distance, $1.rect.width * $1.rect.height) }.map { ($0.id, $0.rect) }
    }

    // MARK: A new box at the end of a line

    /// The line arrives at the bar with its name, and no other box is below it.
    func place(from: UUID, end: CGPoint) -> CGRect {
        let size = Self.room(at: scale)
        let old = boxes[from] ?? CGRect(origin: end, size: .zero)
        let x = end.x < old.minX ? end.x - old.minX : max(end.x - old.maxX, 0), y = end.y < old.minY ? end.y - old.minY : max(end.y - old.maxY, 0)
        var rect = CGRect(origin: end, size: size)
        if abs(x) >= abs(y) {
            rect.origin = CGPoint(x: x < 0 ? end.x - size.width : end.x, y: end.y - min(size.height / 2, 24))
        } else {
            rect.origin = CGPoint(x: end.x - size.width / 2, y: y < 0 ? end.y - size.height : end.y)
        }
        while let other = boxes.values.filter({ $0.insetBy(dx: -8, dy: -8).intersects(rect) }).map(\.maxY).max() { rect.origin.y = other + 26 }
        return rect
    }

    /// No box is smaller.
    static let least = CGSize(width: 80, height: 44)

    /// For a box that nobody drew, but someone wants to write in: as large on
    /// the screen on every map.
    static func room(at scale: CGFloat) -> CGSize {
        CGSize(width: min(max(240 / scale, 150), 600), height: min(max(96 / scale, 84), 260))
    }

    // MARK: Crossing out

    /// Lines whose words lie below a scribble. Those go first, and the line
    /// itself only with the next one.
    func words(below scribble: Scribble, on plan: MapPlan, _ map: MindMap) -> Set<UUID> {
        let named = map.words(on: plan).filter { scribble.share(of: $0.value) >= 0.5 }
        return Set(named.keys)
    }

    /// The boxes below a scribble. One that stays inside of a box is only about
    /// something in it.
    func boxes(below scribble: Scribble) -> Set<UUID> {
        let near = 6 / scale, over = scribble.bounds.insetBy(dx: -near, dy: -near)
        return Set(boxes.filter { _, rect in
            let isAcross = over.minX <= rect.minX && over.maxX >= rect.maxX, isDown = over.minY <= rect.minY && over.maxY >= rect.maxY
            return (isAcross || isDown) && scribble.share(of: rect) >= 0.5
        }.keys)
    }

    /// The lines below a scribble that lies on empty paper. Branches share a
    /// part of their way, and there all of them are meant.
    func lines(below scribble: Scribble, on plan: MapPlan) -> (above: Set<UUID>, between: Set<UUID>) {
        let step = 3 / scale
        func covered(_ way: [CGPoint]) -> CGFloat {
            zip(way, way.dropFirst()).reduce(0) { sum, side in
                let length = Self.distance(side.0, side.1), parts = max(Int((length / step).rounded(.up)), 1)
                let below = (0..<parts).count { part in
                    let share = (CGFloat(part) + 0.5) / CGFloat(parts)
                    return scribble.covers(CGPoint(x: side.0.x + (side.1.x - side.0.x) * share, y: side.0.y + (side.1.y - side.0.y) * share))
                }
                return sum + length * CGFloat(below) / CGFloat(parts)
            }
        }
        let branches = plan.branches.map { (id: $0.child, length: covered($0.points)) }
        let curves = plan.curves.map { id, curve in (id: id, length: covered((0...24).map { curve.point(at: CGFloat($0) / 24) })) }
        let most = max(branches.map(\.length).max() ?? 0, curves.map(\.length).max() ?? 0)
        guard most * scale >= 12 else { return ([], []) }
        func isMeant(_ length: CGFloat) -> Bool { length >= most * 0.9 }
        return (Set(branches.filter { isMeant($0.length) }.map(\.id)), Set(curves.filter { isMeant($0.length) }.map(\.id)))
    }

    // MARK: Measuring

    /// What lies close together is one place.
    static func places(of rects: [CGRect], scale: CGFloat) -> [[Int]] {
        guard scale > 0, !rects.isEmpty else { return [] }
        let letter = InkLines.letterHeight(of: rects), near = min(max(letter * 1.5, 24 / scale), 80 / scale)
        // Around a "=" in a row there is a lot more room than between two rows.
        let beside = min(max(letter * 3.5, 60 / scale), 200 / scale)
        func isNear(_ a: CGRect, _ b: CGRect) -> Bool {
            let aside = max(a.minX, b.minX) - min(a.maxX, b.maxX), apart = max(a.minY, b.minY) - min(a.maxY, b.maxY)
            return aside <= near && apart <= near || aside <= beside && apart <= letter * 0.3
        }
        var place = Array(rects.indices)
        func first(_ number: Int) -> Int {
            var number = number
            while place[number] != number { number = place[number] }
            return number
        }
        for number in rects.indices {
            for other in 0..<number where isNear(rects[number], rects[other]) { place[first(number)] = first(other) }
        }
        let all = Dictionary(grouping: rects.indices, by: first).values.sorted { $0[0] < $1[0] }
        // Nobody writes letters as tall as this.
        return all.filter { $0.allSatisfy { rects[$0].height * scale <= 200 } }
    }

    /// Which line some writing belongs to: it goes through it or right beside
    /// it. Of several, the one closest to its middle.
    static func way(at rects: [CGRect], scale: CGFloat, _ ways: [[CGPoint]]) -> Int? {
        let area = around(rects).insetBy(dx: -14 / scale, dy: -14 / scale), middle = CGPoint(x: area.midX, y: area.midY)
        var best: (way: Int, distance: CGFloat)?
        for (number, way) in ways.enumerated() {
            // Branches share the first part of their way. There the box counts
            // that is closest.
            let end = way.last.map { distance($0, middle) * 0.02 } ?? 0
            for (from, to) in zip(way, way.dropFirst()) {
                let steps = max(Int((distance(from, to) * scale / 10).rounded(.up)), 1)
                for step in 0...steps {
                    let share = CGFloat(step) / CGFloat(steps)
                    let point = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
                    guard area.contains(point) else { continue }
                    let away = distance(point, middle) + end
                    if best.map({ away < $0.distance }) != false { best = (number, away) }
                }
            }
        }
        return best?.way
    }

    static func around(_ rects: [CGRect]) -> CGRect { around(rects.flatMap { [CGPoint(x: $0.minX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY)] }) }

    static func around(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var low = first, high = first
        for point in points {
            low = CGPoint(x: min(low.x, point.x), y: min(low.y, point.y))
            high = CGPoint(x: max(high.x, point.x), y: max(high.y, point.y))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    private static func length(_ points: [CGPoint]) -> CGFloat { zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) } }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    static func distance(_ rect: CGRect, _ point: CGPoint) -> CGFloat {
        hypot(max(rect.minX - point.x, point.x - rect.maxX, 0), max(rect.minY - point.y, point.y - rect.maxY, 0))
    }

    /// How far inside.
    private static func depth(of point: CGPoint, in rect: CGRect) -> CGFloat {
        max(min(point.x - rect.minX, rect.maxX - point.x, point.y - rect.minY, rect.maxY - point.y), 0)
    }
}

// MARK: On the map

extension MindMap {
    /// Where the words of all lines are in sight.
    func words(on plan: MapPlan) -> [UUID: CGRect] {
        guard look.showsLines else { return plan.words }
        return lines.filter { !$0.words.isEmpty }.reduce(into: plan.words) { places, line in
            guard let middle = plan.curves[line.id]?.middle else { return }
            let size = MapArtist.size(of: line.words)
            places[line.id] = CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
        }
    }

    /// The ways of all lines in sight, by their `id`.
    func ways(on plan: MapPlan) -> [(line: UUID, points: [CGPoint])] {
        let curves = look.showsLines ? plan.curves : [:]
        return plan.branches.map { ($0.child, $0.points) } + curves.map { id, curve in (id, (0...24).map { curve.point(at: CGFloat($0) / 24) }) }
    }

    /// A box where someone drew it. Without a line it is loose.
    @discardableResult
    mutating func draw(_ rect: CGRect, under parent: UUID? = nil) -> UUID {
        let id = add(MapBox(title: ""), under: parent ?? middle.id)
        put(id, in: rect)
        if parent == nil { change(id) { $0.isLoose = true } }
        return id
    }

    mutating func put(_ id: UUID, in rect: CGRect) {
        let size = CGSize(width: max(rect.width, MapPen.least.width), height: max(rect.height, MapPen.least.height))
        let place = CGPoint(x: rect.minX + size.width / 2 - center.x, y: rect.minY + size.height / 2 - center.y)
        change(id) {
            $0.room = size
            $0.place = place
        }
    }

    /// The first line to a loose box is its branch. Later ones only say that
    /// two boxes belong together.
    mutating func link(_ from: UUID, _ to: UUID) {
        guard self[from]?.parent != to, self[to]?.parent != from || self[to]?.isLoose == true else {
            // It was loose below the middle, and now there is a line.
            if self[from]?.isLoose == true { change(from) { $0.isLoose = nil } }
            return
        }
        if self[to]?.isLoose == true, canMove([to], under: from) {
            attach(to, under: from)
        } else if self[from]?.isLoose == true, canMove([from], under: to) {
            attach(from, under: to)
        } else {
            connect(from, to)
        }
    }

    /// The line above a box goes. The box and what is below it stay in place.
    mutating func cut(above id: UUID) {
        guard id != middle.id, let box = self[id], box.isLoose != true else { return }
        if box.parent != middle.id { move([id], under: middle.id) }
        change(id) {
            $0.place = box.place
            $0.isLoose = true
            $0.lineWords = nil
        }
    }

    /// Below another box, but still where it is.
    private mutating func attach(_ id: UUID, under parent: UUID) {
        let place = self[id]?.place
        move([id], under: parent)
        change(id) {
            $0.place = place
            $0.isLoose = nil
        }
    }

    /// More room to the right and below. The corner stays where it is.
    mutating func makeRoom(for rect: CGRect, in id: UUID, _ old: CGRect) {
        if id == middle.id {
            // Its centre never moves, so it grows to both sides.
            let half = CGSize(width: max(rect.maxX - old.midX, old.width / 2), height: max(rect.maxY - old.midY, old.height / 2))
            change(id) { $0.room = CGSize(width: (half.width * 2).rounded(.up), height: (half.height * 2).rounded(.up)) }
            return
        }
        // Whole points, as it is drawn. Half a point more, and the corner moves.
        let size = CGSize(
            width: (max(rect.maxX, old.maxX) - old.minX).rounded(.up), height: (max(rect.maxY, old.maxY) - old.minY).rounded(.up)
        )
        guard size != old.size else { return }
        change(id) {
            $0.room = size
            $0.place?.x += (size.width - old.width) / 2
            $0.place?.y += (size.height - old.height) / 2
        }
    }
}
