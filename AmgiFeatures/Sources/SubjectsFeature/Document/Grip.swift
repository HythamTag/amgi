//
//  Grip.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// What one or two fingers on a thing mean. One moves it, a point of its frame
/// or two fingers change its size. Everything else is left to the paper, which scrolls
/// and zooms.
struct Grip: Equatable {
    /// The thing below the fingers.
    struct Hold: Equatable {
        /// It has its frame, so it follows at once. Any other one has to be held
        /// for a moment: paper is scrolled far more often than it is changed.
        var isChosen: Bool
        var canMove = true
        var point: SizePoint?
        /// Both fingers of a pinch are on it.
        var takesTwo = false
        /// Only a change of span should take a two-finger scroll away from the content.
        var needsSpread = false
        /// Beside it a second finger can come, and one alone scrolls.
        var isBeside = false
    }

    enum Part: Equatable { case whole, point(SizePoint), both }
    enum Step: Equatable { case wait, start, change, fail }

    /// `nil` until it is clear what the fingers want.
    private(set) var part: Part?
    /// Goes up when one finger becomes two: what follows starts from there.
    private(set) var turn = 0
    private let hold: Hold
    private var first: [CGPoint]
    private(set) var now: [CGPoint]

    /// Points on the screen. A finger is never quite still.
    private static let still: CGFloat = 8, stillOnPaper: CGFloat = 10, spread: CGFloat = 6
    static let holdTime = 0.3

    init(_ hold: Hold, at points: [CGPoint]) {
        self.hold = hold
        first = points
        now = points
    }

    /// Another finger came down.
    /// - Returns: `nil` when it has nothing to do with this.
    mutating func add(_ points: [CGPoint], _ hold: Hold?) -> Step? {
        guard points.count == 2, hold?.takesTwo == true, part == nil || part == .whole else { return part == nil ? .fail : nil }
        let isMoving = part != nil
        first = points
        now = points
        guard isMoving else { return .wait }
        part = .both
        turn += 1
        return .change
    }

    mutating func move(to points: [CGPoint]) -> Step {
        guard points.count == first.count else { return .fail }
        now = points
        if part != nil { return .change }
        if points.count == 2 {
            let spread = abs(length(now) - length(first))
            let travel = distance(middle(now), middle(first))
            if hold.needsSpread && spread <= Self.spread && travel > Self.still { return .fail }
            guard spread > Self.spread || (!hold.needsSpread && travel > Self.still) else { return .wait }
            part = .both
            return .start
        }
        let way = distance(now[0], first[0])
        guard hold.isChosen else { return way > Self.stillOnPaper ? .fail : .wait }
        guard way > Self.still else { return .wait }
        guard !hold.isBeside, hold.point != nil || hold.canMove else { return .fail }
        part = hold.point.map(Part.point) ?? .whole
        return .start
    }

    /// The finger has been still for a moment.
    mutating func held() -> Step {
        guard part == nil, now.count == 1, hold.canMove, hold.point == nil, !hold.isChosen else { return part == nil ? .wait : .change }
        part = .whole
        return .start
    }

    // MARK: How far

    var start: CGPoint { middle(first) }
    var place: CGPoint { middle(now) }
    var move: CGSize { CGSize(width: place.x - start.x, height: place.y - start.y) }
    /// How much larger two fingers want it.
    var factor: CGFloat {
        let before = length(first)
        return part == .both && before > 1 ? max(length(now), 1) / before : 1
    }
    /// How much further apart they are, on the screen.
    var growth: CGFloat { part == .both ? length(now) - length(first) : 0 }
    /// It stays as they began: nobody keeps two fingers level all the way.
    func way(isStrict: Bool = false) -> PinchWay { PinchWay(first, isStrict: isStrict) }
    /// A horizontal or vertical spread adds points along one axis. A diagonal pinch scales both.
    func resizing(_ size: CGSize, scale: CGFloat = 1) -> CGSize {
        guard part == .both, scale > 0 else { return size }
        return switch way() {
        case .wide: CGSize(width: size.width + growth / scale, height: size.height)
        case .high: CGSize(width: size.width, height: size.height + growth / scale)
        case .both: CGSize(width: size.width * factor, height: size.height * factor)
        }
    }

    /// Only the dimension available to the divider can change.
    func dockGrowth(across: Bool, span: CGFloat) -> CGFloat {
        switch way() {
        case .both: span * (factor - 1)
        case .wide: across ? growth : 0
        case .high: across ? 0 : growth
        }
    }

    var hasMoved: Bool { hypot(move.width, move.height) > Self.still || abs(factor - 1) > 0.02 }

    private func length(_ points: [CGPoint]) -> CGFloat { points.count == 2 ? distance(points[0], points[1]) : 0 }
    private func middle(_ points: [CGPoint]) -> CGPoint {
        CGPoint(x: points.reduce(0) { $0 + $1.x } / CGFloat(max(points.count, 1)), y: points.reduce(0) { $0 + $1.y } / CGFloat(max(points.count, 1)))
    }
    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}

extension Grip.Hold {
    /// How far beside its points a chosen thing still takes a finger, and two
    /// of them. Small things would be hard to catch.
    private static let reach: CGFloat = 24, wide: CGFloat = 44, near: CGFloat = 12

    /// - Parameter rect: of the thing on the screen, as the points are.
    /// - Parameter points: those that change its size.
    /// - Parameter frame: where the points are, when that is not around it.
    /// - Parameter screen: what covers half of it is no thing to pinch, or
    ///   nobody could zoom there.
    /// - Returns: `nil` when the fingers mean something else.
    static func at(
        _ points: [CGPoint], _ rect: CGRect, isChosen: Bool, points sizes: [SizePoint], frame: CGRect? = nil, canMove: Bool = true, screen: CGSize
    ) -> Self? {
        let isLarge = rect.width > screen.width / 2 && rect.height > screen.height / 2
        let around = rect.insetBy(dx: -(isChosen ? wide : near), dy: -(isChosen ? wide : near))
        var hold = Self(isChosen: isChosen, canMove: canMove)
        hold.takesTwo = points.count == 2 && (isChosen || !isLarge) && points.allSatisfy(around.contains)
        guard points.count == 1, let point = points.first else { return hold.takesTwo ? hold : nil }
        if isChosen {
            // The middle of a small thing still moves it.
            let core = rect.insetBy(dx: min(14, rect.width / 4), dy: min(14, rect.height / 4))
            if !core.contains(point) { hold.point = nearest(sizes, to: point, on: frame ?? SizePoint.frame(around: rect)) }
            guard hold.point == nil, !rect.contains(point) else { return hold }
            hold.isBeside = true
            return around.contains(point) ? hold : nil
        }
        return rect.contains(point) ? hold : nil
    }

    private static func nearest(_ sizes: [SizePoint], to point: CGPoint, on frame: CGRect) -> SizePoint? {
        var nearest: SizePoint?, least = reach
        for size in sizes {
            let place = size.point(of: frame), distance = hypot(place.x - point.x, place.y - point.y)
            if distance <= least { (nearest, least) = (size, distance) }
        }
        return nearest
    }
}
