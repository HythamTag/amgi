//
//  AskPlace.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the window with an answer opens: beside the loop, and over it only
/// where there is no other room.
struct AskPlace: Equatable {
    static let margin = WindowPlace.margin
    private static let gap: CGFloat = 14
    /// Less is no room for an answer.
    private static let least: CGFloat = 320

    var rect: CGRect
    /// It ends at the loop, so it grows to the top.
    var isAbove = false

    init(for wish: CGSize, beside loop: CGRect, in room: CGSize) {
        let free = CGSize(width: max(room.width - 2 * Self.margin, 0), height: max(room.height - 2 * Self.margin, 0))
        var size = CGSize(width: min(wish.width, free.width), height: min(wish.height, free.height))
        let right = room.width - Self.margin, end = room.height - Self.margin
        var corner = CGPoint(x: loop.midX - size.width / 2, y: loop.minY)
        if loop.maxX + Self.gap + size.width <= right {
            corner.x = loop.maxX + Self.gap
        } else if loop.minX - Self.gap - size.width >= Self.margin {
            corner.x = loop.minX - Self.gap - size.width
        } else {
            let below = end - loop.maxY - Self.gap, above = loop.minY - Self.gap - Self.margin
            if below >= min(Self.least, size.height), below >= min(above, size.height) {
                size.height = min(size.height, below)
                corner.y = loop.maxY + Self.gap
            } else if above >= min(Self.least, size.height) {
                size.height = min(size.height, above)
                corner.y = loop.minY - Self.gap - size.height
                isAbove = true
            } else {
                // The corner of the screen that is furthest away.
                corner = CGPoint(x: loop.midX < room.width / 2 ? right : 0, y: loop.midY < room.height / 2 ? end : 0)
                isAbove = corner.y > 0
            }
        }
        rect = Self.kept(CGRect(origin: corner, size: size), in: room)
    }

    /// Sharing the same side as the video uses one column. The video ends
    /// exactly where the bottom panel starts, even as the keyboard moves.
    static func column(in room: CGSize, video: VideoDock, videoShare: Double, ask: VideoDock) -> CGRect? {
        guard video.isAcross, video == ask, room.height >= 400 else { return nil }
        let rect = video.rect(of: videoShare, in: room, isBare: false)
        return rect.width >= 280 ? rect : nil
    }

    static func videoHeight(in column: CGSize, share: Double) -> CGFloat {
        let share = dockShare(share, on: .bottom, in: column)
        return VideoDock.bottom.rect(of: share, in: column, isBare: false).minY
    }

    /// Keep a usable answer area and leave space for the document when the video is open too.
    static func dockShare(_ share: Double, on dock: VideoDock, in room: CGSize) -> Double {
        let span = dock.isAcross ? room.width : room.height
        guard span > 0 else { return FileShare.near(share) }
        let minimum: CGFloat = dock.isAcross ? 280 : 320
        let mostForPage = 1 - min(Double(minimum / span), 0.65)
        return FileShare.near(min(share, mostForPage))
    }

    /// All of it can be seen.
    static func kept(_ rect: CGRect, in room: CGSize) -> CGRect {
        let size = CGSize(width: min(rect.width, max(room.width - 2 * margin, 0)), height: min(rect.height, max(room.height - 2 * margin, 0)))
        return CGRect(
            x: max(min(rect.minX, room.width - margin - size.width), margin), y: max(min(rect.minY, room.height - margin - size.height), margin),
            width: size.width, height: size.height
        )
    }
}
