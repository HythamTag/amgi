//
//  VideoPlace.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the small window of the video is, and how large. It is kept as a
/// share of the free room, so it stays at its edge when the iPad is turned.
struct VideoPlace: Equatable {
    typealias Corner = WindowPlace.Corner

    static let header: CGFloat = 44
    static let margin = WindowPlace.margin
    private static let leastWidth: CGFloat = 240
    private static let leastList: CGFloat = 140

    /// 0 is the left edge, 1 the right one.
    var x: CGFloat = 0
    var y: CGFloat = 0
    var width: CGFloat = 380
    /// The height of what was said, below the video.
    var list: CGFloat = 300

    /// Away from the edge it lies at, where there is room to grow.
    var corner: Corner { WindowPlace(x: x, y: y, width: width, height: 0).corner }

    func size(in room: CGSize, showsList: Bool) -> CGSize {
        let most = CGSize(width: max(room.width - 2 * Self.margin, 0), height: max(room.height - 2 * Self.margin, 0))
        let least = Self.header + (showsList ? Self.leastList : 0)
        let width = min(max(self.width, Self.leastWidth), most.width, max(most.height - least, 0) * 16 / 9).rounded()
        let video = (width * 9 / 16).rounded(.up) + Self.header
        return CGSize(width: width, height: showsList ? min(video + max(list, Self.leastList), most.height) : video)
    }

    func rect(in room: CGSize, showsList: Bool) -> CGRect {
        let size = size(in: room, showsList: showsList)
        return WindowPlace(x: x, y: y, width: size.width, height: size.height).rect(in: room)
    }

    // MARK: Moving

    func moved(by way: CGSize, in room: CGSize, showsList: Bool) -> Self {
        let size = size(in: room, showsList: showsList)
        let place = WindowPlace(x: x, y: y, width: size.width, height: size.height).moved(by: way, in: room)
        return Self(x: place.x, y: place.y, width: width, list: list)
    }

    /// After the finger let go: a small gap to an edge is never wanted.
    func settled(in room: CGSize, showsList: Bool) -> Self {
        let size = size(in: room, showsList: showsList)
        let place = WindowPlace(x: x, y: y, width: size.width, height: size.height).settled(in: room)
        return Self(x: place.x, y: place.y, width: width, list: list)
    }

    /// With its corner there, as far as that is in the room.
    func at(_ origin: CGPoint, in room: CGSize, showsList: Bool) -> Self {
        let size = size(in: room, showsList: showsList)
        let place = WindowPlace(x: x, y: y, width: size.width, height: size.height).at(origin, in: room)
        return Self(x: place.x, y: place.y, width: width, list: list)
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
        let place = WindowPlace(x: new.x, y: new.y, width: size.width, height: size.height)
            .at(CGPoint(x: corner.isLeft ? old.maxX - size.width : old.minX, y: corner.isTop ? old.maxY - size.height : old.minY), in: room)
        return Self(x: place.x, y: place.y, width: new.width, list: new.list)
    }

    /// Between two fingers. The middle stays.
    func scaled(by factor: CGFloat, in room: CGSize, showsList: Bool) -> Self {
        let old = rect(in: room, showsList: showsList)
        var new = self
        new.width = old.width * factor
        if showsList { new.list = (old.height - Self.header - old.width * 9 / 16) * factor }
        new = new.kept(in: room, showsList: showsList)
        let size = new.size(in: room, showsList: showsList)
        let place = WindowPlace(x: new.x, y: new.y, width: size.width, height: size.height)
            .at(CGPoint(x: old.midX - size.width / 2, y: old.midY - size.height / 2), in: room)
        return Self(x: place.x, y: place.y, width: new.width, list: new.list)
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
