//
//  VideoDock.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// Where the video lies: in a small window in front of the slides, or at one of
/// the four edges, and the slides make room for it.
enum VideoDock: String, CaseIterable, Identifiable, Sendable {
    case window, left, right, top, bottom

    static let key = "video.dock"
    /// Below the video, for the bar of the iPad.
    private static let foot: CGFloat = 20

    var id: Self { self }

    var label: String {
        switch self {
        case .window: L("Small Window")
        case .left: L("Left")
        case .right: L("Right")
        case .top: L("Top")
        case .bottom: L("Bottom")
        }
    }

    var symbol: String {
        switch self {
        case .window: "pip"
        case .left: "rectangle.lefthalf.inset.filled"
        case .right: "rectangle.righthalf.inset.filled"
        case .top: "rectangle.tophalf.inset.filled"
        case .bottom: "rectangle.bottomhalf.inset.filled"
        }
    }

    /// Beside the slides, and not above or below them.
    var isAcross: Bool { self == .left || self == .right }

    /// What it takes away from the slides.
    /// - Parameters:
    ///   - share: of the slides.
    ///   - isBare: without its list. It needs no more height than its picture
    ///     then.
    func room(of share: Double, in size: CGSize, isBare: Bool) -> EdgeInsets {
        let rest = 1 - FileShare.near(share), foot = self == .bottom ? Self.foot : 0
        let high = min(size.height * rest, isBare ? VideoPlace.header + size.width * 9 / 16 + foot : .infinity)
        return switch self {
        case .window: EdgeInsets()
        case .left: EdgeInsets(top: 0, leading: size.width * rest, bottom: 0, trailing: 0)
        case .right: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: size.width * rest)
        case .top: EdgeInsets(top: high, leading: 0, bottom: 0, trailing: 0)
        case .bottom: EdgeInsets(top: 0, leading: 0, bottom: high, trailing: 0)
        }
    }

    /// Its own place.
    func rect(of share: Double, in size: CGSize, isBare: Bool) -> CGRect {
        let room = room(of: share, in: size, isBare: isBare)
        return switch self {
        case .window: .zero
        case .left: CGRect(x: 0, y: 0, width: room.leading, height: size.height)
        case .right: CGRect(x: size.width - room.trailing, y: 0, width: room.trailing, height: size.height)
        case .top: CGRect(x: 0, y: 0, width: size.width, height: room.top)
        case .bottom: CGRect(x: 0, y: size.height - room.bottom, width: size.width, height: room.bottom)
        }
    }

    /// The line between it and the slides, from the left or from the top.
    func line(of rect: CGRect) -> CGFloat {
        switch self {
        case .window: 0
        case .left: rect.maxX
        case .right: rect.minX
        case .top: rect.maxY
        case .bottom: rect.minY
        }
    }

    /// What the slides get when that line is pulled somewhere.
    func share(at line: CGFloat, in size: CGSize) -> Double {
        let length = isAcross ? size.width : size.height
        guard length > 0 else { return VideoLook.half }
        return FileShare.near(self == .left || self == .top ? 1 - line / length : line / length)
    }
}
