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

    /// The edge, unless it is a small window.
    var side: FileSide? { FileSide(rawValue: rawValue) }
    var label: String { side?.label ?? L("Small Window") }
    var symbol: String { side?.symbol ?? "pip" }
    var isAcross: Bool { side?.isAcross == true }

    /// Above and below the slides, a bare player fits the picture and captions.
    private func high(in size: CGSize, isBare: Bool, captionHeight: CGFloat) -> CGFloat {
        isBare ? VideoPlace.header + size.width * 9 / 16 + captionHeight + (self == .bottom ? Self.foot : 0) : .infinity
    }

    /// What it takes away from the slides.
    /// - Parameters:
    ///   - share: of the slides.
    ///   - isBare: without its list.
    func room(of share: Double, in size: CGSize, isBare: Bool, captionHeight: CGFloat = 0) -> EdgeInsets {
        side?.room(of: share, in: size, high: high(in: size, isBare: isBare, captionHeight: captionHeight)) ?? EdgeInsets()
    }

    /// Its own place.
    func rect(of share: Double, in size: CGSize, isBare: Bool, captionHeight: CGFloat = 0) -> CGRect {
        side?.rect(of: share, in: size, high: high(in: size, isBare: isBare, captionHeight: captionHeight)) ?? .zero
    }

    /// The line between it and the slides, from the left or from the top.
    func line(of rect: CGRect) -> CGFloat { side?.line(of: rect) ?? 0 }

    /// What the slides get when that line is pulled somewhere.
    func share(at line: CGFloat, in size: CGSize) -> Double { side?.share(at: line, in: size) ?? VideoLook.half }
}
