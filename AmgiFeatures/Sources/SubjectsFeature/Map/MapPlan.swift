//
//  MapPlan.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// How large a box is, and its title bar: lines arrive there.
struct MapSize: Equatable, Sendable {
    var size: CGSize
    var head: CGFloat
    /// Of the words on the line that leads to it.
    var words = CGSize.zero
}

/// Where everything on a map lies. No box lies on another one while the map
/// tidies up by itself.
struct MapPlan: Equatable, Sendable {
    /// From a box to one below it, with corners.
    struct Branch: Equatable, Sendable {
        var parent: UUID
        var child: UUID
        var points: [CGPoint]

        fileprivate var length: CGFloat {
            zip(points, points.dropFirst()).reduce(0) { $0 + abs($1.0.x - $1.1.x) + abs($1.0.y - $1.1.y) }
        }
    }

    /// Only what is in sight.
    private(set) var rects: [UUID: CGRect] = [:]
    private(set) var branches: [Branch] = []
    private(set) var frames: [UUID: CGRect] = [:]
    /// Thin lines between the rows of a table.
    private(set) var rules: [[CGPoint]] = []
    /// The centres of the buttons that fold.
    private(set) var folds: [UUID: CGPoint] = [:]
    /// The lines between any two boxes.
    private(set) var curves: [UUID: MapCurve] = [:]
    /// Where the words of a branch stand, by the box it leads to.
    private(set) var words: [UUID: CGRect] = [:]

    /// Between a box and the next level, with room for the folding button.
    static let across: CGFloat = 72
    /// Between two boxes of one level.
    static let between: CGFloat = 26
    /// From a box to its folding button, and to the line that all branches
    /// share.
    static let fold: CGFloat = 22, trunk: CGFloat = 46
    /// Around what is in a frame.
    static let edge: CGFloat = 22

    /// Everything, or `nil` for a map that has nothing yet.
    var bounds: CGRect? {
        let all = Array(rects.values) + Array(frames.values)
        return all.dropFirst().reduce(all.first) { $0?.union($1) }
    }

    init(_ map: MindMap, sizes: [UUID: MapSize]) {
        let maker = Maker(map: map, families: map.families, sizes: sizes)
        var all = maker.piece(of: map.middle, shape: map.shape(below: map.middle.id), side: .right)
        let box = all.box
        all.move(x: map.center.x - box.midX, y: map.center.y - box.midY)
        take(all)
        if !map.isTidy { free(map, maker) }
        // Branches share a part of their way. With the longest at the bottom,
        // each part has the colour of the next box it leads to.
        branches = branches.map { ($0, $0.length) }.sorted { $0.1 > $1.1 }.map(\.0)
        let named = branches.filter { sizes[$0.child].map { $0.words != .zero } == true }, there = named.isEmpty ? [] : Array(rects.values)
        for branch in named { words[branch.child] = Self.place(for: sizes[branch.child]?.words ?? .zero, on: branch.points, besides: there) }
        for line in map.lines {
            // A box that is folded away stands behind the one that holds it.
            guard let from = shown(line.from, in: map), let to = shown(line.to, in: map), from != to else { continue }
            let others = rects.filter { $0.key != from && $0.key != to }.map(\.value)
            curves[line.id] = MapCurve(from: rects[from] ?? .zero, to: rects[to] ?? .zero, around: others)
        }
    }

    /// The box itself, or the one that it is folded into.
    func shown(_ id: UUID, in map: MindMap) -> UUID? {
        rects[id] == nil ? map.parents(of: id).first { rects[$0.id] != nil }?.id : id
    }

    /// In the middle of the last part of a way that has room for it. That part
    /// belongs to no other branch. Between two boxes that stand close to each
    /// other it is shorter than it wants to be.
    fileprivate static func place(for size: CGSize, on points: [CGPoint], besides boxes: [CGRect]) -> CGRect {
        var best = CGRect.zero
        let parts = zip(points, points.dropFirst()).reversed()
        for (share, (from, to)) in [0.5, 0.3, 0.7, 0.15, 0.85].flatMap({ share in parts.map { (share, $0) } }) where best.width < size.width {
            let middle = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
            let half = boxes.reduce(size.width / 2) { half, box in
                guard box.minY < middle.y + size.height / 2, box.maxY > middle.y - size.height / 2 else { return half }
                return min(half, max(box.minX - middle.x, middle.x - box.maxX, 0) - 2)
            }
            let width = max(half * 2, size.height)
            guard width > best.width else { continue }
            best = CGRect(x: middle.x - width / 2, y: middle.y - size.height / 2, width: width, height: size.height)
        }
        return best
    }

    /// The highest box at a point: they never lie on each other, but by hand
    /// they can.
    func box(at point: CGPoint) -> UUID? {
        rects.filter { $0.value.contains(point) }.min { $0.value.width * $0.value.height < $1.value.width * $1.value.height }?.key
    }

    private mutating func take(_ piece: Block) {
        rects = piece.rects
        branches = piece.branches
        frames = piece.frames
        rules = piece.rules
        folds = piece.folds
    }
}

// MARK: Tidy

private enum Side { case left, right }

/// A box with everything below it, already in its place among itself.
private struct Block {
    let id: UUID
    var box: CGRect
    /// Where lines arrive.
    var anchor: CGFloat
    var bounds: CGRect
    var rects: [UUID: CGRect]
    var branches: [MapPlan.Branch] = []
    var frames: [UUID: CGRect] = [:]
    var rules: [[CGPoint]] = []
    var folds: [UUID: CGPoint] = [:]

    init(_ id: UUID, _ size: MapSize) {
        self.id = id
        box = CGRect(origin: .zero, size: size.size)
        anchor = min(size.head, size.size.height) / 2
        bounds = box
        rects = [id: box]
    }

    mutating func move(x: CGFloat, y: CGFloat) {
        guard x != 0 || y != 0 else { return }
        box = box.offsetBy(dx: x, dy: y)
        anchor += y
        bounds = bounds.offsetBy(dx: x, dy: y)
        rects = rects.mapValues { $0.offsetBy(dx: x, dy: y) }
        frames = frames.mapValues { $0.offsetBy(dx: x, dy: y) }
        folds = folds.mapValues { CGPoint(x: $0.x + x, y: $0.y + y) }
        rules = rules.map { $0.map { CGPoint(x: $0.x + x, y: $0.y + y) } }
        for number in branches.indices {
            branches[number].points = branches[number].points.map { CGPoint(x: $0.x + x, y: $0.y + y) }
        }
    }

    mutating func take(_ other: Block) {
        bounds = bounds.union(other.bounds)
        rects.merge(other.rects) { $1 }
        frames.merge(other.frames) { $1 }
        folds.merge(other.folds) { $1 }
        branches += other.branches
        rules += other.rules
    }

    mutating func frame() {
        let frame = bounds.insetBy(dx: -MapPlan.edge, dy: -MapPlan.edge)
        frames[id] = frame
        bounds = frame
    }
}

private struct Maker {
    let map: MindMap
    let families: [UUID: [MapBox]]
    let sizes: [UUID: MapSize]

    private typealias Plan = MapPlan

    func children(of box: MapBox) -> [MapBox] { box.isFolded ? [] : families[box.id] ?? [] }

    /// - Parameter shape: how everything below this box stands.
    func piece(of box: MapBox, shape inherited: MapShape, side: Side) -> Block {
        var own = Block(box.id, sizes[box.id] ?? MapSize(size: CGSize(width: 160, height: 44), head: 44))
        let isMiddle = box.id == map.middle.id
        var shape = box.shape ?? inherited
        if shape.isOnlyForTheMiddle, !isMiddle { shape = .right }
        // Along a line to the right it would run into its parent.
        if shape == .timeLine, side == .left { shape = .right }
        let children = children(of: box)
        if !children.isEmpty {
            switch shape {
            case .right: columns(&own, children, shape, side)
            case .bothSides:
                let right = children.prefix((children.count + 1) / 2)
                columns(&own, Array(right), .right, .right)
                columns(&own, Array(children.dropFirst(right.count)), .right, .left)
            case .down: down(&own, children, side)
            case .list: list(&own, children)
            case .timeLine: timeLine(&own, children)
            case .frame: grid(&own, children)
            case .table: table(&own, children)
            case .star: star(&own, children)
            }
        }
        if !isMiddle, families[box.id] != nil { own.folds[box.id] = fold(of: own, box.isFolded ? .right : shape, side) }
        if box.isFramed, own.frames[box.id] == nil { own.frame() }
        return own
    }

    private func fold(of piece: Block, _ shape: MapShape, _ side: Side) -> CGPoint {
        switch shape {
        case .down: CGPoint(x: piece.box.midX, y: piece.box.maxY + Plan.fold)
        case .list: CGPoint(x: piece.box.minX + Plan.edge, y: piece.box.maxY + Plan.fold)
        default:
            CGPoint(x: side == .right ? piece.box.maxX + Plan.fold : piece.box.minX - Plan.fold, y: piece.anchor)
        }
    }

    /// The last part of the lines to these boxes: it is as long as their words.
    private func end(_ children: [MapBox], _ least: CGFloat) -> CGFloat {
        children.reduce(least) { max($0, words(of: $1).width + 20) }
    }

    private func words(of box: MapBox) -> CGSize { sizes[box.id]?.words ?? .zero }

    /// Below each other, on one side of the box.
    private func columns(_ own: inout Block, _ children: [MapBox], _ shape: MapShape, _ side: Side) {
        guard !children.isEmpty else { return }
        var top: CGFloat = 0
        var pieces = children.map { piece(of: $0, shape: shape, side: side) }
        let across = Plan.trunk + end(children, Plan.across - Plan.trunk)
        let edge = side == .right ? own.box.maxX + across : own.box.minX - across
        for number in pieces.indices {
            let bounds = pieces[number].bounds
            pieces[number].move(x: side == .right ? edge - bounds.minX : edge - bounds.maxX, y: top - bounds.minY)
            top += bounds.height + Plan.between
        }
        // The box stands in front of the middle of its children.
        let middle = (pieces[0].anchor + pieces[pieces.count - 1].anchor) / 2
        let start = side == .right ? own.box.maxX : own.box.minX
        let trunk = side == .right ? start + Plan.trunk : start - Plan.trunk
        for (var child, box) in zip(pieces, children) {
            child.move(x: 0, y: own.anchor - middle)
            let end = side == .right ? child.box.minX : child.box.maxX
            own.branches.append(.init(parent: own.id, child: box.id, points: [
                CGPoint(x: start, y: own.anchor), CGPoint(x: trunk, y: own.anchor), CGPoint(x: trunk, y: child.anchor),
                CGPoint(x: end, y: child.anchor),
            ]))
            own.take(child)
        }
    }

    /// Beside each other, below the box.
    private func down(_ own: inout Block, _ children: [MapBox], _ side: Side) {
        let top = own.box.maxY + Plan.trunk + children.reduce(Plan.across - Plan.trunk) { max($0, words(of: $1).height + 16) }
        var left: CGFloat = 0
        var pieces = children.map { piece(of: $0, shape: .down, side: side) }
        for (number, child) in children.enumerated() {
            // The words stand above the box and can be wider than it.
            let box = pieces[number].box, bounds = pieces[number].bounds, half = words(of: child).width / 2
            let before = max(bounds.minX - (box.midX - half), 0), after = max(box.midX + half - bounds.maxX, 0)
            pieces[number].move(x: left + before - bounds.minX, y: top - bounds.minY)
            left += before + bounds.width + after + Plan.between
        }
        let middle = (pieces[0].box.midX + pieces[pieces.count - 1].box.midX) / 2, trunk = own.box.maxY + Plan.trunk
        for (var child, box) in zip(pieces, children) {
            child.move(x: own.box.midX - middle, y: 0)
            let words = words(of: box)
            if words != .zero { own.bounds = own.bounds.union(CGRect(x: child.box.midX - words.width / 2, y: trunk, width: words.width, height: words.height)) }
            own.branches.append(.init(parent: own.id, child: box.id, points: [
                CGPoint(x: own.box.midX, y: own.box.maxY), CGPoint(x: own.box.midX, y: trunk), CGPoint(x: child.box.midX, y: trunk),
                CGPoint(x: child.box.midX, y: child.box.minY),
            ]))
            own.take(child)
        }
    }

    /// Below each other and a little to the right, as in a list.
    private func list(_ own: inout Block, _ children: [MapBox]) {
        let trunk = own.box.minX + Plan.edge, left = trunk + end(children, 34)
        var top = own.box.maxY + Plan.trunk
        for box in children {
            // Its line comes in from the left, also on the left of the map.
            var child = piece(of: box, shape: .list, side: .right)
            child.move(x: left - child.bounds.minX, y: top - child.bounds.minY)
            top = child.bounds.maxY + Plan.between
            own.branches.append(.init(parent: own.id, child: box.id, points: [
                CGPoint(x: trunk, y: own.box.maxY), CGPoint(x: trunk, y: child.anchor), CGPoint(x: child.box.minX, y: child.anchor),
            ]))
            own.take(child)
        }
    }

    /// Along a line to the right, by turns above and below it.
    private func timeLine(_ own: inout Block, _ children: [MapBox]) {
        let line = own.anchor, start = own.box.maxX
        var free = [start + Plan.across - 18, start + Plan.across - 18], last = start
        for (number, box) in children.enumerated() {
            var child = piece(of: box, shape: .list, side: .right)
            let isAbove = number.isMultiple(of: 2), row = isAbove ? 0 : 1
            // The line goes up or down left of everything that belongs to the
            // box, so it never crosses that.
            let stem = end([box], 18)
            let bounds = child.bounds, left = max(free[row], last + Plan.between) + stem
            child.move(x: left - bounds.minX, y: isAbove ? line - Plan.trunk - bounds.maxY : line + Plan.trunk - bounds.minY)
            free[row] = child.bounds.maxX + Plan.between
            last = child.bounds.minX - stem
            own.branches.append(.init(parent: own.id, child: box.id, points: [
                CGPoint(x: start, y: line), CGPoint(x: last, y: line), CGPoint(x: last, y: child.anchor), CGPoint(x: child.box.minX, y: child.anchor),
            ]))
            own.take(child)
        }
    }

    /// All in one frame, in a few columns.
    private func grid(_ own: inout Block, _ children: [MapBox]) {
        let pieces = children.map { piece(of: $0, shape: .list, side: .right) }
        let columns = max(Int(Double(pieces.count).squareRoot().rounded(.up)), 1)
        rows(&own, stride(from: 0, to: pieces.count, by: columns).map { Array(pieces[$0..<min($0 + columns, pieces.count)]) }, gap: Plan.between)
        own.frame()
    }

    /// Each child starts a row, and its children are the fields beside it.
    private func table(_ own: inout Block, _ children: [MapBox]) {
        let all = children.map { child in
            var head = child
            head.isFolded = true
            var first = piece(of: head, shape: .list, side: .right)
            if child.isFolded || families[child.id] == nil { return [first] }
            // The button to fold a row stands between its first two fields.
            first.folds[child.id] = CGPoint(x: first.box.maxX + Plan.fold, y: first.anchor)
            return [first] + self.children(of: child).map { piece(of: $0, shape: .list, side: .right) }
        }
        let tops = rows(&own, all, gap: Plan.fold * 2)
        for top in tops.dropFirst() {
            own.rules.append([CGPoint(x: own.bounds.minX, y: top), CGPoint(x: own.bounds.maxX, y: top)])
        }
        own.frame()
    }

    /// Lays pieces out below the box, in columns that all rows share. Returns
    /// the height between each row and the one before.
    @discardableResult
    private func rows(_ own: inout Block, _ all: [[Block]], gap: CGFloat) -> [CGFloat] {
        let count = all.map(\.count).max() ?? 0
        let widths = (0..<count).map { column in all.compactMap { $0.indices.contains(column) ? $0[column].bounds.width : nil }.max() ?? 0 }
        var top = own.box.maxY + Plan.between, tops: [CGFloat] = []
        for row in all {
            tops.append(top - Plan.between / 2)
            var left = own.box.minX
            for (column, one) in row.enumerated() {
                var piece = one
                piece.move(x: left - piece.bounds.minX, y: top - piece.bounds.minY)
                left += widths[column] + gap
                own.take(piece)
            }
            top += (row.map(\.bounds.height).max() ?? 0) + Plan.between
        }
        return tops
    }

    /// Around the box. The circle is as small as it can be.
    private func star(_ own: inout Block, _ children: [MapBox]) {
        let center = CGPoint(x: own.box.midX, y: own.box.midY), step = 2 * CGFloat.pi / CGFloat(children.count)
        var pieces: [Block] = [], ways: [CGPoint] = []
        for (number, box) in children.enumerated() {
            let turn = -CGFloat.pi / 2 + step * (CGFloat(number) + 0.5)
            // A screen is wider than it is tall, and so are the boxes.
            ways.append(CGPoint(x: 1.4 * cos(turn), y: sin(turn)))
            pieces.append(piece(of: box, shape: .right, side: cos(turn) >= -0.001 ? .right : .left))
        }
        func place(_ radius: CGFloat) {
            for number in pieces.indices {
                let box = pieces[number].box, way = ways[number]
                let x = center.x + radius * way.x, y = center.y + radius * way.y
                pieces[number].move(x: x - box.midX, y: y - box.midY)
            }
        }
        func isFree() -> Bool {
            let rects = [own.box] + pieces.map(\.bounds)
            for (number, rect) in rects.enumerated() {
                let wide = rect.insetBy(dx: -Plan.between, dy: -Plan.between)
                if rects[(number + 1)...].contains(where: wide.intersects) { return false }
            }
            var taken = rects
            for (piece, box) in zip(pieces, children) where words(of: box) != .zero {
                let place = MapPlan.place(for: words(of: box), on: MapPlan.straight(from: own.box, to: piece.box), besides: [])
                if taken.contains(where: place.insetBy(dx: -3, dy: 0).intersects) { return false }
                taken.append(place)
            }
            return true
        }
        var radius: CGFloat = 180
        place(radius)
        while !isFree(), radius < 40_000 {
            radius *= 1.12
            place(radius)
        }
        for piece in pieces {
            own.branches.append(.init(parent: own.id, child: piece.id, points: MapPlan.straight(from: own.box, to: piece.box)))
            own.take(piece)
        }
    }
}

// MARK: By hand

extension MapPlan {
    /// The shortest way between the centres, from edge to edge.
    static func straight(from: CGRect, to: CGRect) -> [CGPoint] {
        [edge(of: from, towards: to), edge(of: to, towards: from)]
    }

    fileprivate static func edge(of rect: CGRect, towards other: CGRect) -> CGPoint {
        let x = other.midX - rect.midX, y = other.midY - rect.midY
        guard x != 0 || y != 0 else { return CGPoint(x: rect.midX, y: rect.midY) }
        let factor = min(
            x == 0 ? .infinity : rect.width / 2 / abs(x), y == 0 ? .infinity : rect.height / 2 / abs(y), 1
        )
        return CGPoint(x: rect.midX + x * factor, y: rect.midY + y * factor)
    }

    /// Every box where someone put it. One without a place stands where it
    /// would in a tidy map, seen from its parent, or below that when there is
    /// something already.
    private mutating func free(_ map: MindMap, _ maker: Maker) {
        let tidy = rects, middle = map.middle.id
        var placed: [UUID: CGRect] = [middle: tidy[middle] ?? .zero]
        let shown = map.rows().map(\.box).filter { $0.id != middle }
        for box in shown {
            guard let place = box.place, let size = tidy[box.id]?.size else { continue }
            placed[box.id] = CGRect(
                x: map.center.x + place.x - size.width / 2, y: map.center.y + place.y - size.height / 2, width: size.width, height: size.height
            )
        }
        for box in shown where placed[box.id] == nil {
            guard let own = tidy[box.id], let parent = box.parent, let before = tidy[parent], let now = placed[parent] else { continue }
            var rect = own.offsetBy(dx: now.minX - before.minX, dy: now.minY - before.minY)
            while let other = placed.values.filter({ $0.insetBy(dx: -Self.between / 2, dy: -Self.between / 2).intersects(rect) }).map(\.maxY).max() {
                rect.origin.y = other + Self.between
            }
            placed[box.id] = rect
        }
        rects = placed
        rules = []
        folds = [:]
        frames = [:]
        branches = shown.compactMap { box in
            guard box.isLoose != true, let parent = box.parent, let from = placed[parent], let to = placed[box.id] else { return nil }
            return Branch(parent: parent, child: box.id, points: Self.way(from: from, maker.head(of: parent), to: to, maker.head(of: box.id)))
        }
        for box in shown where maker.families[box.id] != nil {
            guard let rect = placed[box.id] else { continue }
            let first = branches.first { $0.parent == box.id }?.points
            folds[box.id] = first.map { Self.along($0, Self.fold) } ?? CGPoint(x: rect.maxX + Self.fold, y: rect.minY + maker.head(of: box.id) / 2)
        }
        for box in map.boxes where box.isFramed {
            let all = map.branch(of: box.id).compactMap { placed[$0.id] }
            guard let first = all.first else { continue }
            frames[box.id] = all.dropFirst().reduce(first) { $0.union($1) }.insetBy(dx: -Self.edge, dy: -Self.edge)
        }
    }

    /// Sideways when there is room between them, or else up or down.
    private static func way(from: CGRect, _ fromHead: CGFloat, to: CGRect, _ toHead: CGFloat) -> [CGPoint] {
        let start = from.minY + min(fromHead, from.height) / 2, end = to.minY + min(toHead, to.height) / 2
        if to.minX - from.maxX > 8 || from.minX - to.maxX > 8 {
            let isRight = to.minX > from.maxX
            let x = isRight ? from.maxX : from.minX, last = isRight ? to.minX : to.maxX
            let turn = isRight ? min(x + trunk, last - 4) : max(x - trunk, last + 4)
            return [CGPoint(x: x, y: start), CGPoint(x: turn, y: start), CGPoint(x: turn, y: end), CGPoint(x: last, y: end)]
        }
        let isBelow = to.midY > from.midY
        let y = isBelow ? from.maxY : from.minY, last = isBelow ? to.minY : to.maxY
        return [
            CGPoint(x: from.midX, y: y), CGPoint(x: from.midX, y: (y + last) / 2), CGPoint(x: to.midX, y: (y + last) / 2),
            CGPoint(x: to.midX, y: last),
        ]
    }

    /// The point on a way at this distance from its start.
    static func along(_ points: [CGPoint], _ distance: CGFloat) -> CGPoint {
        var rest = distance
        for (from, to) in zip(points, points.dropFirst()) {
            let length = hypot(to.x - from.x, to.y - from.y)
            if length >= rest, length > 0 {
                return CGPoint(x: from.x + (to.x - from.x) * rest / length, y: from.y + (to.y - from.y) * rest / length)
            }
            rest -= length
        }
        return points.last ?? .zero
    }
}

private extension Maker {
    func head(of id: UUID) -> CGFloat { sizes[id]?.head ?? 44 }
}

/// A line from edge to edge, a little bent, so that it does not look like a
/// branch.
struct MapCurve: Equatable, Sendable {
    let start: CGPoint
    let end: CGPoint
    /// What bends it.
    let first: CGPoint
    let second: CGPoint

    /// - Parameter others: it goes around these boxes where it can.
    init(from: CGRect, to: CGRect, around others: [CGRect] = []) {
        self.init(from: from, to: to, bend: 0.22, most: 90)
        let near = from.union(to).insetBy(dx: -300, dy: -300), others = others.filter(near.intersects)
        var least = cost(others, ends: [from, to])
        for (bend, most) in [(-0.22, 90), (0.45, 190), (-0.45, 190), (0.9, 380), (-0.9, 380)] as [(CGFloat, CGFloat)] where least > 0 {
            let other = MapCurve(from: from, to: to, bend: bend, most: most)
            // A wide way around has to be worth it.
            let cost = other.cost(others, ends: [from, to]) + abs(bend)
            guard cost < least else { continue }
            self = other
            least = cost
        }
    }

    private init(from: CGRect, to: CGRect, bend: CGFloat, most: CGFloat) {
        let x = to.midX - from.midX, y = to.midY - from.midY, length = hypot(x, y)
        let part = length > 0 ? min(max(length * bend, -most), most) / length : 0
        // It leaves a box where it is going to, also when it goes around.
        let turn = CGPoint(x: (from.midX + to.midX) / 2 - y * part, y: (from.midY + to.midY) / 2 + x * part)
        let start = MapPlan.edge(of: from, towards: CGRect(origin: turn, size: .zero))
        let end = MapPlan.edge(of: to, towards: CGRect(origin: turn, size: .zero))
        self.start = start
        self.end = end
        first = CGPoint(x: start.x + (turn.x - start.x) * 0.7, y: start.y + (turn.y - start.y) * 0.7)
        second = CGPoint(x: end.x + (turn.x - end.x) * 0.7, y: end.y + (turn.y - end.y) * 0.7)
    }

    /// How much of it lies on boxes. Its words on one are the worst.
    private func cost(_ others: [CGRect], ends: [CGRect]) -> CGFloat {
        let words = CGRect(x: middle.x - 50, y: middle.y - 14, width: 100, height: 28)
        var cost: CGFloat = others.contains(where: words.intersects) ? 20 : ends.contains(where: words.intersects) ? 10 : 0
        for step in 2..<23 {
            let point = point(at: CGFloat(step) / 24)
            if others.contains(where: { $0.contains(point) }) { cost += 1 }
        }
        return cost
    }

    /// From 0 at its start to 1 at its end.
    func point(at way: CGFloat) -> CGPoint {
        let back = 1 - way
        let a = back * back * back, b = 3 * back * back * way, c = 3 * back * way * way, d = way * way * way
        let x = a * start.x + b * first.x + c * second.x + d * end.x
        let y = a * start.y + b * first.y + c * second.y + d * end.y
        return CGPoint(x: x, y: y)
    }

    /// Its words stand here.
    var middle: CGPoint {
        CGPoint(x: (start.x + 3 * first.x + 3 * second.x + end.x) / 8, y: (start.y + 3 * first.y + 3 * second.y + end.y) / 8)
    }

    /// The two sides of an arrow at its end, or at its start.
    func arrow(atStart: Bool) -> (CGPoint, tip: CGPoint, CGPoint) {
        let tip = atStart ? start : end, from = atStart ? first : second
        let turn = atan2(tip.y - from.y, tip.x - from.x)
        func side(_ by: CGFloat) -> CGPoint { CGPoint(x: tip.x - 13 * cos(turn + by), y: tip.y - 13 * sin(turn + by)) }
        return (side(0.5), tip, side(-0.5))
    }
}
