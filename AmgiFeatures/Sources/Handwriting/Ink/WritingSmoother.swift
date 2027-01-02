//
//  WritingSmoother.swift
//  Handwriting
//

package import CoreGraphics
import Foundation
package import PencilKit

/// Makes the shape of a letter calmer without moving its corners or its ends.
package enum WritingSmoother {
    /// The same line with less shaking and cleaner stems.
    ///
    /// Points keep their time, size, opacity, force and angles. A highlighter,
    /// an erased line or a line with fewer than five points stays as it is.
    package static func corrected(_ stroke: PKStroke) -> PKStroke {
        guard stroke.ink.inkType != .marker, stroke.mask == nil else { return stroke }
        let old = stroke.path.map { $0 }
        guard old.count >= 5 else { return stroke }
        let way = stroke.transform
        guard abs(way.a * way.d - way.b * way.c) > 1e-6 else { return stroke }
        let back = way.inverted()
        let page = old.map { $0.location.applying(way) }
        let smoothed = smoothed(page)
        let change = zip(page, smoothed).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
        guard change >= 0.2 else { return stroke }
        var points = old
        for index in 1..<(old.count - 1) {
            let point = old[index]
            points[index] = PKStrokePoint(
                location: smoothed[index].applying(back), timeOffset: point.timeOffset, size: point.size, opacity: point.opacity,
                force: point.force, azimuth: point.azimuth, altitude: point.altitude
            )
        }
        return PKStroke(
            ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
            transform: stroke.transform, mask: stroke.mask
        )
    }

    private static func smoothed(_ points: [CGPoint]) -> [CGPoint] {
        let count = points.count
        guard count >= 5 else { return points }
        let lengths = arcLengths(points)
        guard let total = lengths.last, total > 0.5 else { return points }
        // A small reach finds sharp turns and lets round curves be round.
        let reach = min(max(total * 0.02, 1.5), 3.5), turns = turns(points, lengths, reach: reach)
        var weights = [CGFloat](repeating: 1, count: count)
        weights[0] = 0
        weights[count - 1] = 0
        for index in 1..<(count - 1) {
            let turn = abs(turns[index])
            guard turn >= 0.85 else { continue }
            let left = (max(0, index - 2)..<index).map { abs(turns[$0]) }.max() ?? 0
            let right = ((index + 1)..<min(count, index + 3)).map { abs(turns[$0]) }.max() ?? 0
            guard turn >= left * 1.2, turn > right * 1.2 else { continue }
            weights[index] = 0
            if index - 1 > 0 { weights[index - 1] = min(weights[index - 1], 0.25) }
            if index + 1 < count - 1 { weights[index + 1] = min(weights[index + 1], 0.25) }
        }
        func relax(_ current: [CGPoint], by factor: CGFloat) -> [CGPoint] {
            let lengths = arcLengths(current)
            var result = current
            for index in 1..<(current.count - 1) {
                let weight = weights[index]
                guard weight > 1e-5 else { continue }
                let before = lengths[index] - lengths[index - 1], after = lengths[index + 1] - lengths[index]
                let both = before + after
                guard before > 1e-6, after > 1e-6, both > 1e-6 else { continue }
                let share = before / both, point = current[index]
                let target = CGPoint(
                    x: current[index - 1].x + (current[index + 1].x - current[index - 1].x) * share,
                    y: current[index - 1].y + (current[index + 1].y - current[index - 1].y) * share
                )
                let pull = weight * factor
                result[index] = CGPoint(
                    x: point.x + (target.x - point.x) * pull, y: point.y + (target.y - point.y) * pull
                )
            }
            return result
        }
        // Taubin passes: the second one puts back what the first one shrank.
        var result = points
        for _ in 0..<2 {
            result = relax(result, by: 0.5)
            result = relax(result, by: -0.52)
        }
        return straightened(result)
    }

    private static func arcLengths(_ points: [CGPoint]) -> [CGFloat] {
        var lengths = [CGFloat](repeating: 0, count: points.count)
        for index in 1..<points.count {
            lengths[index] = lengths[index - 1] + hypot(
                points[index].x - points[index - 1].x, points[index].y - points[index - 1].y
            )
        }
        return lengths
    }

    private static func turns(_ points: [CGPoint], _ lengths: [CGFloat], reach: CGFloat) -> [CGFloat] {
        var found = [CGFloat](repeating: 0, count: points.count)
        for index in 1..<(points.count - 1) {
            var left = index
            while left > 0, lengths[index] - lengths[left] < reach { left -= 1 }
            var right = index
            while right < points.count - 1, lengths[right] - lengths[index] < reach { right += 1 }
            let ax = points[index].x - points[left].x, ay = points[index].y - points[left].y
            let bx = points[right].x - points[index].x, by = points[right].y - points[index].y
            guard hypot(ax, ay) > 1e-6, hypot(bx, by) > 1e-6 else { continue }
            let incoming = atan2(ay, ax), outgoing = atan2(by, bx)
            found[index] = atan2(sin(outgoing - incoming), cos(outgoing - incoming))
        }
        return found
    }

    /// A stem that is almost straight becomes straight, uneven spacing included.
    private static func straightened(_ points: [CGPoint]) -> [CGPoint] {
        let count = points.count
        guard count >= 5 else { return points }
        let lengths = arcLengths(points)
        guard let total = lengths.last, total >= 5 else { return points }
        let start = points[0], end = points[count - 1]
        let chord = hypot(end.x - start.x, end.y - start.y)
        guard chord >= total * 0.72 else { return points }
        let ux = (end.x - start.x) / chord, uy = (end.y - start.y) / chord
        var farthest: CGFloat = 0
        for point in points {
            let across = -(point.x - start.x) * uy + (point.y - start.y) * ux
            farthest = max(farthest, abs(across))
        }
        guard farthest <= max(1.0, min(2.0, total * 0.03)) else { return points }
        var result = points
        for index in 1..<(count - 1) {
            let share = lengths[index] / total
            result[index] = CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share)
        }
        return result
    }
}
