//
//  VideoPlace.swift
//  SubjectsFeature
//

import CoreGraphics

/// Where the small window of the video is, and how large. It is kept as a
/// share of the free room, so it stays at its edge when the iPad is turned.
struct VideoPlace: Equatable {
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
    /// Optional so older windows still open at the natural picture size.
    var pictureHeight: CGFloat?
    var transcriptHeight: CGFloat?

    func window(in room: CGSize, showsList: Bool, captionHeight: CGFloat = 0) -> WindowPlace {
        let available = CGSize(width: room.width, height: max(0, room.height - captionHeight))
        let size = size(in: available, showsList: showsList)
        return WindowPlace(x: x, y: y, width: size.width, height: size.height + captionHeight)
    }

    static func minimum(showsList: Bool, captionHeight: CGFloat = 0) -> CGSize {
        CGSize(width: leastWidth, height: (showsList ? 320 : 180) + captionHeight)
    }

    func size(in room: CGSize, showsList: Bool) -> CGSize {
        let most = CGSize(width: max(room.width - 2 * Self.margin, 0), height: max(room.height - 2 * Self.margin, 0))
        if let height = showsList ? transcriptHeight : pictureHeight {
            return CGSize(width: min(max(width, Self.leastWidth), most.width), height: min(max(height, showsList ? 320 : 180), most.height))
        }
        let least = Self.header + (showsList ? Self.leastList : 0)
        let width = min(max(self.width, Self.leastWidth), most.width, max(most.height - least, 0) * 16 / 9).rounded()
        let video = (width * 9 / 16).rounded(.up) + Self.header + WindowPlace.gripInset
        return CGSize(width: width, height: showsList ? min(video + max(list, Self.leastList), most.height) : min(video, most.height))
    }
}
