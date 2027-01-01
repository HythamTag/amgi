//
//  WritingSmoother.swift
//  Handwriting
//

package import CoreGraphics
import Foundation
package import PencilKit

package enum WritingSmoother {
    package static func corrected(_ stroke: PKStroke) -> PKStroke {
        let old = stroke.path.map { $0 }
        guard old.count >= 5, stroke.mask == nil, stroke.ink.inkType != .marker else { return stroke }
        let points = old.indices.map { index -> PKStrokePoint in
            let point = old[index]
            guard index > 0, index < old.count - 1 else { return point }
            let before = old[index - 1].location
            let after = old[index + 1].location
            let incoming = atan2(point.location.y - before.y, point.location.x - before.x)
            let outgoing = atan2(after.y - point.location.y, after.x - point.location.x)
            let turn = atan2(sin(outgoing - incoming), cos(outgoing - incoming))
            guard abs(turn) < 0.85 else { return point }
            let location = CGPoint(
                x: (before.x + 2 * point.location.x + after.x) / 4,
                y: (before.y + 2 * point.location.y + after.y) / 4
            )
            return PKStrokePoint(
                location: location, timeOffset: point.timeOffset, size: point.size, opacity: point.opacity,
                force: point.force, azimuth: point.azimuth, altitude: point.altitude
            )
        }
        return PKStroke(
            ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
            transform: stroke.transform, mask: stroke.mask
        )
    }
}
