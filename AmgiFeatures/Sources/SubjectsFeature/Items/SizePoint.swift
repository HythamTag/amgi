//
//  SizePoint.swift
//  SubjectsFeature
//

import CoreGraphics

/// One of the eight points around a chosen thing. The four at its corners
/// change both ways, the four between them only one.
enum SizePoint: CaseIterable, Sendable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

    /// -1 at the left edge, 1 at the right one, 0 between them.
    var x: CGFloat {
        switch self {
        case .topLeft, .left, .bottomLeft: -1
        case .top, .bottom: 0
        case .topRight, .right, .bottomRight: 1
        }
    }

    /// -1 at the upper edge, 1 at the lower one, 0 between them.
    var y: CGFloat {
        switch self {
        case .topLeft, .top, .topRight: -1
        case .left, .right: 0
        case .bottomLeft, .bottom, .bottomRight: 1
        }
    }

    var isCorner: Bool { x != 0 && y != 0 }

    func point(of rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX + x * rect.width / 2, y: rect.midY + y * rect.height / 2)
    }

    /// Closer to each other, a finger would take the wrong one.
    private static let least: CGFloat = 60

    /// Where the points are around a thing. A small one has more air around it,
    /// so that there is room for all of them.
    /// - Parameter rect: on the screen.
    static func frame(around rect: CGRect) -> CGRect {
        rect.insetBy(dx: min((rect.width - least) / 2, 0), dy: min((rect.height - least) / 2, 0))
    }
}

/// What two fingers change, from how they lie: beside each other the width, one
/// above the other the height, and across both.
enum PinchWay: Sendable {
    case wide, high, both

    /// - Parameters:
    ///   - fingers: where they were at first.
    ///   - isStrict: for what does not look right any more in another shape,
    ///     such as a photo. Fingers are never quite level.
    init(_ fingers: [CGPoint], isStrict: Bool = false) {
        guard fingers.count == 2 else {
            self = .both
            return
        }
        let across = abs(fingers[0].x - fingers[1].x), down = abs(fingers[0].y - fingers[1].y)
        // How far from level they may be, as a slope: 27° and 14°.
        let most: CGFloat = isStrict ? 0.25 : 0.5
        self = down <= across * most ? .wide : across <= down * most ? .high : .both
    }
}
