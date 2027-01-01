//
//  WindowPlace.swift
//  SubjectsFeature
//

import CoreGraphics

/// Position and size of a floating panel, shared by the video and AI windows.
struct WindowPlace: Equatable {
    struct Corner: Equatable {
        var isLeft: Bool
        var isTop: Bool
    }

    static let margin: CGFloat = 12
    private static let pull: CGFloat = 28

    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    var corner: Corner { Corner(isLeft: x > 0.5, isTop: y > 0.5) }

    func rect(in room: CGSize) -> CGRect {
        let size = CGSize(
            width: min(max(width, 0), max(room.width - 2 * Self.margin, 0)),
            height: min(max(height, 0), max(room.height - 2 * Self.margin, 0))
        )
        let free = Self.free(size, in: room)
        return CGRect(
            x: Self.margin + free.width * x, y: Self.margin + free.height * y, width: size.width, height: size.height
        )
    }

    func at(_ origin: CGPoint, in room: CGSize) -> Self {
        var new = self
        let free = Self.free(rect(in: room).size, in: room)
        new.x = free.width > 0 ? min(max((origin.x - Self.margin) / free.width, 0), 1) : 0
        new.y = free.height > 0 ? min(max((origin.y - Self.margin) / free.height, 0), 1) : 0
        return new
    }

    func moved(by way: CGSize, in room: CGSize) -> Self {
        at(rect(in: room).offsetBy(dx: way.width, dy: way.height).origin, in: room)
    }

    func settled(in room: CGSize) -> Self {
        var new = self
        let free = Self.free(rect(in: room).size, in: room)
        func near(_ share: CGFloat, _ length: CGFloat) -> CGFloat {
            share * length < Self.pull ? 0 : (1 - share) * length < Self.pull ? 1 : share
        }
        new.x = near(x, free.width)
        new.y = near(y, free.height)
        return new
    }

    func resized(by way: CGSize, at corner: Corner, in room: CGSize, minimum: CGSize) -> Self {
        let old = rect(in: room), wide = corner.isLeft ? -way.width : way.width, high = corner.isTop ? -way.height : way.height
        var new = self
        new.width = old.width + wide
        new.height = old.height + high
        new = new.kept(in: room, minimum: minimum)
        let size = new.rect(in: room).size
        return new.at(
            CGPoint(x: corner.isLeft ? old.maxX - size.width : old.minX, y: corner.isTop ? old.maxY - size.height : old.minY),
            in: room
        )
    }

    func scaled(by factor: CGFloat, in room: CGSize, minimum: CGSize) -> Self {
        let old = rect(in: room)
        var new = self
        new.width = old.width * factor
        new.height = old.height * factor
        new = new.kept(in: room, minimum: minimum)
        let size = new.rect(in: room).size
        return new.at(CGPoint(x: old.midX - size.width / 2, y: old.midY - size.height / 2), in: room)
    }

    /// Detects a push over an edge, rather than a throw into a corner.
    static func dock(of window: CGRect, finger: CGPoint, in room: CGSize) -> VideoDock? {
        let across = max(min(window.width / 3, 140), 1), near = CGRect(origin: .zero, size: room).insetBy(dx: 24, dy: 0)
        let pushes: [(dock: VideoDock, push: CGFloat)] = [
            (.left, max((margin - window.minX) / across, finger.x < near.minX ? 1 : 0)),
            (.right, max((window.maxX - room.width + margin) / across, finger.x > near.maxX ? 1 : 0)),
            (.top, (margin - window.minY) / 44),
            (.bottom, (window.maxY - room.height + margin) / max(min(window.height / 3, 140), 1)),
        ]
        return pushes.max { $0.push < $1.push }.flatMap { $0.push >= 1 ? $0.dock : nil }
    }

    private func kept(in room: CGSize, minimum: CGSize) -> Self {
        var new = self
        new.width = min(max(width, minimum.width), max(room.width - 2 * Self.margin, 0))
        new.height = min(max(height, minimum.height), max(room.height - 2 * Self.margin, 0))
        return new
    }

    private static func free(_ size: CGSize, in room: CGSize) -> CGSize {
        CGSize(width: max(room.width - 2 * margin - size.width, 0), height: max(room.height - 2 * margin - size.height, 0))
    }
}
