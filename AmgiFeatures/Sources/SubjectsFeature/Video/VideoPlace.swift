//
//  VideoPlace.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the small window of the video is, and how large. It is kept as a
/// share of the free room, so it stays at its edge when the iPad is turned.
struct VideoPlace: Equatable {
    /// The corner someone pulls. The other one stays.
    struct Corner: Equatable {
        var isLeft: Bool
        var isTop: Bool
    }

    static let header: CGFloat = 44
    static let margin: CGFloat = 12
    private static let leastWidth: CGFloat = 240
    private static let leastList: CGFloat = 140
    /// So near to an edge it goes there by itself.
    private static let pull: CGFloat = 28

    /// 0 is the left edge, 1 the right one.
    var x: CGFloat = 0
    var y: CGFloat = 0
    var width: CGFloat = 380
    /// The height of what was said, below the video.
    var list: CGFloat = 300

    /// Away from the edge it lies at, where there is room to grow.
    var corner: Corner { Corner(isLeft: x > 0.5, isTop: y > 0.5) }

    func size(in room: CGSize, showsList: Bool) -> CGSize {
        let most = CGSize(width: max(room.width - 2 * Self.margin, 0), height: max(room.height - 2 * Self.margin, 0))
        let least = Self.header + (showsList ? Self.leastList : 0)
        let width = min(max(self.width, Self.leastWidth), most.width, max(most.height - least, 0) * 16 / 9).rounded()
        let video = (width * 9 / 16).rounded(.up) + Self.header
        return CGSize(width: width, height: showsList ? min(video + max(list, Self.leastList), most.height) : video)
    }

    func rect(in room: CGSize, showsList: Bool) -> CGRect {
        let size = size(in: room, showsList: showsList), free = Self.free(size, in: room)
        return CGRect(origin: CGPoint(x: Self.margin + free.width * x, y: Self.margin + free.height * y), size: size)
    }

    private static func free(_ size: CGSize, in room: CGSize) -> CGSize {
        CGSize(width: max(room.width - 2 * margin - size.width, 0), height: max(room.height - 2 * margin - size.height, 0))
    }

    // MARK: Moving

    func moved(by way: CGSize, in room: CGSize, showsList: Bool) -> Self {
        at(rect(in: room, showsList: showsList).offsetBy(dx: way.width, dy: way.height).origin, in: room, showsList: showsList)
    }

    /// After the finger let go: a small gap to an edge is never wanted.
    func settled(in room: CGSize, showsList: Bool) -> Self {
        var new = self
        let free = Self.free(size(in: room, showsList: showsList), in: room)
        func near(_ share: CGFloat, _ length: CGFloat) -> CGFloat { share * length < Self.pull ? 0 : (1 - share) * length < Self.pull ? 1 : share }
        new.x = near(x, free.width)
        new.y = near(y, free.height)
        return new
    }

    /// The edge a window lies down at, because someone pushed it over it. Only
    /// a real push counts: people also throw it into a corner.
    /// - Parameter finger: who holds its end arrives there before the window.
    static func dock(of window: CGRect, finger: CGPoint, in room: CGSize) -> VideoDock? {
        let across = max(min(window.width / 3, 140), 1), near = CGRect(origin: .zero, size: room).insetBy(dx: 24, dy: 0)
        // At the top the hand has less way: it holds the bar of the window.
        let pushes: [(dock: VideoDock, push: CGFloat)] = [
            (.left, max((margin - window.minX) / across, finger.x < near.minX ? 1 : 0)),
            (.right, max((window.maxX - room.width + margin) / across, finger.x > near.maxX ? 1 : 0)),
            (.top, (margin - window.minY) / 44),
            (.bottom, (window.maxY - room.height + margin) / max(min(window.height / 3, 140), 1)),
        ]
        return pushes.max { $0.push < $1.push }.flatMap { $0.push >= 1 ? $0.dock : nil }
    }

    /// With its corner there, as far as that is in the room.
    func at(_ origin: CGPoint, in room: CGSize, showsList: Bool) -> Self {
        var new = self
        let free = Self.free(size(in: room, showsList: showsList), in: room)
        new.x = free.width > 0 ? min(max((origin.x - Self.margin) / free.width, 0), 1) : 0
        new.y = free.height > 0 ? min(max((origin.y - Self.margin) / free.height, 0), 1) : 0
        return new
    }

    // MARK: Size

    /// The corner across stays where it is.
    func resized(by way: CGSize, at corner: Corner, in room: CGSize, showsList: Bool) -> Self {
        let old = rect(in: room, showsList: showsList)
        let wide = corner.isLeft ? -way.width : way.width, high = corner.isTop ? -way.height : way.height
        var new = self
        if showsList {
            new.width = old.width + wide
            new.list = old.height - Self.header - old.width * 9 / 16 + high - wide * 9 / 16
        } else {
            // The video keeps its shape, so the longer way counts.
            new.width = old.width + (wide.magnitude > high.magnitude * 16 / 9 ? wide : high * 16 / 9)
        }
        new = new.kept(in: room, showsList: showsList)
        let size = new.size(in: room, showsList: showsList)
        return new.at(CGPoint(x: corner.isLeft ? old.maxX - size.width : old.minX, y: corner.isTop ? old.maxY - size.height : old.minY), in: room, showsList: showsList)
    }

    /// Between two fingers. The middle stays.
    func scaled(by factor: CGFloat, in room: CGSize, showsList: Bool) -> Self {
        let old = rect(in: room, showsList: showsList)
        var new = self
        new.width = old.width * factor
        if showsList { new.list = (old.height - Self.header - old.width * 9 / 16) * factor }
        new = new.kept(in: room, showsList: showsList)
        let size = new.size(in: room, showsList: showsList)
        return new.at(CGPoint(x: old.midX - size.width / 2, y: old.midY - size.height / 2), in: room, showsList: showsList)
    }

    /// Nothing is remembered that can't be seen: the next pull counts at once.
    private func kept(in room: CGSize, showsList: Bool) -> Self {
        var new = self
        let size = size(in: room, showsList: showsList)
        new.width = size.width
        if showsList { new.list = max(size.height - Self.header - size.width * 9 / 16, Self.leastList) }
        return new
    }
}
