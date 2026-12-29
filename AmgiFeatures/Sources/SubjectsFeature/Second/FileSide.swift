//
//  FileSide.swift
//  SubjectsFeature
//

import SwiftUI
import Theme

/// One of the four edges of the pages. A second file or a video can lie there,
/// and the pages make room for it.
enum FileSide: String, CaseIterable, Identifiable, Sendable {
    case left, right, top, bottom

    /// Remembered for each way to hold the iPad: a side that is good across is
    /// too narrow upright.
    static let wideKey = "subjects.second.side.wide", tallKey = "subjects.second.side.tall"

    var id: Self { self }

    var label: String {
        switch self {
        case .left: L("Left")
        case .right: L("Right")
        case .top: L("Top")
        case .bottom: L("Bottom")
        }
    }

    var symbol: String {
        switch self {
        case .left: "rectangle.lefthalf.inset.filled"
        case .right: "rectangle.righthalf.inset.filled"
        case .top: "rectangle.tophalf.inset.filled"
        case .bottom: "rectangle.bottomhalf.inset.filled"
        }
    }

    /// Beside the pages, and not above or below them.
    var isAcross: Bool { self == .left || self == .right }

    /// Where two papers have the most room.
    static func usual(in size: CGSize) -> Self { size.width > size.height ? .right : .bottom }

    /// What it takes away from the pages.
    /// - Parameters:
    ///   - share: of the pages.
    ///   - high: more height than this is never needed, above or below them.
    func room(of share: Double, in size: CGSize, high: CGFloat = .infinity) -> EdgeInsets {
        let rest = 1 - FileShare.near(share), high = min(size.height * rest, high)
        return switch self {
        case .left: EdgeInsets(top: 0, leading: size.width * rest, bottom: 0, trailing: 0)
        case .right: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: size.width * rest)
        case .top: EdgeInsets(top: high, leading: 0, bottom: 0, trailing: 0)
        case .bottom: EdgeInsets(top: 0, leading: 0, bottom: high, trailing: 0)
        }
    }

    /// Its own place.
    func rect(of share: Double, in size: CGSize, high: CGFloat = .infinity) -> CGRect {
        let room = room(of: share, in: size, high: high)
        return switch self {
        case .left: CGRect(x: 0, y: 0, width: room.leading, height: size.height)
        case .right: CGRect(x: size.width - room.trailing, y: 0, width: room.trailing, height: size.height)
        case .top: CGRect(x: 0, y: 0, width: size.width, height: room.top)
        case .bottom: CGRect(x: 0, y: size.height - room.bottom, width: size.width, height: room.bottom)
        }
    }

    /// The line between it and the pages, from the left or from the top.
    func line(of rect: CGRect) -> CGFloat {
        switch self {
        case .left: rect.maxX
        case .right: rect.minX
        case .top: rect.maxY
        case .bottom: rect.minY
        }
    }

    /// What the pages get when that line is pulled somewhere.
    func share(at line: CGFloat, in size: CGSize) -> Double {
        let length = isAcross ? size.width : size.height
        guard length > 0 else { return FileShare.half }
        return FileShare.near(self == .left || self == .top ? 1 - line / length : line / length)
    }

    /// Where something goes that a finger holds by its upper edge. In the
    /// middle, and close to the edge where it lies already, it stays.
    static func near(_ finger: CGPoint, in size: CGSize, from now: Self) -> Self? {
        guard size.width > 0, size.height > 0 else { return nil }
        let x = finger.x / size.width, y = finger.y / size.height
        var ways: [(side: Self, away: CGFloat)] = [(.left, x), (.right, 1 - x), (.bottom, 1 - y)]
        // At the left or right the finger is at the top from the beginning. On
        // the way to the other side that must not count.
        if !now.isAcross || (0.3...0.7).contains(x) { ways.append((.top, y)) }
        return ways.filter { $0.side != now && $0.away < 1 / 3 }.min { $0.away < $1.away }?.side
    }
}

/// How much of the room the first of two things gets.
enum FileShare {
    static let key = "subjects.second.share"
    static let half = 0.5

    /// Neither gets too small, and half and half is easy to hit.
    static func near(_ share: Double) -> Double {
        let share = min(max(share, 0.3), 0.7)
        return (share - half).magnitude < 0.03 ? half : share
    }
}

/// Where something comes to lie when the finger lets go.
struct LandingArea: View {
    let rect: CGRect

    @Environment(\.palette) private var palette

    var body: some View {
        let rect = rect.insetBy(dx: 6, dy: 6), shape = RoundedRectangle(cornerRadius: AmgiRadius.control)
        shape.fill(palette.accent.opacity(0.16))
            .overlay { shape.strokeBorder(palette.accent, lineWidth: 2) }
            .frame(width: max(rect.width, 0), height: max(rect.height, 0))
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
            .transition(.opacity)
    }
}
