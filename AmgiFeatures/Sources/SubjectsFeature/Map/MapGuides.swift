//
//  MapGuides.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation

/// Boxes that someone arranges by hand line up with their neighbours: close to
/// the same edge or the same middle, a box goes there, and a thin line says so.
struct MapGuides: Equatable {
    /// So much further the box goes.
    var shift = CGSize.zero
    /// From the furthest box on it to the other end.
    var lines: [[CGPoint]] = []
    /// They get longer and shorter while the box moves along them.
    var places: [CGFloat] { lines.map { $0[0].x == $0[1].x ? $0[0].x : $0[0].y } }

    /// Further away nobody sees that two boxes line up.
    private static let reach: CGFloat = 900

    /// - Parameters:
    ///   - rect: of the box under the finger, where the finger has it.
    ///   - near: from here on it goes there by itself.
    init(for rect: CGRect, among others: [CGRect], near: CGFloat) {
        let around = others.filter { $0.insetBy(dx: -Self.reach, dy: -Self.reach).intersects(rect) }
        func best(_ own: [CGFloat], _ places: (CGRect) -> [CGFloat], _ away: (CGRect) -> CGFloat) -> CGFloat? {
            var found: (move: CGFloat, away: CGFloat)?
            for other in around {
                for (one, place) in zip(own, places(other)) {
                    let move = place - one
                    guard move.magnitude <= near else { continue }
                    // The closest line, and of two the one of the closer box.
                    if let old = found, (old.move.magnitude, old.away) <= (move.magnitude, away(other)) { continue }
                    found = (move, away(other))
                }
            }
            return found?.move
        }
        func across(_ rect: CGRect) -> [CGFloat] { [rect.minX, rect.midX, rect.maxX] }
        func down(_ rect: CGRect) -> [CGFloat] { [rect.minY, rect.midY, rect.maxY] }
        let x = best(across(rect), across) { ($0.midY - rect.midY).magnitude }, y = best(down(rect), down) { ($0.midX - rect.midX).magnitude }
        guard x != nil || y != nil else { return }
        shift = CGSize(width: x ?? 0, height: y ?? 0)
        let new = rect.offsetBy(dx: shift.width, dy: shift.height)
        if x != nil {
            for (number, place) in across(new).enumerated() {
                let same = around.filter { (across($0)[number] - place).magnitude < 0.5 }
                guard !same.isEmpty else { continue }
                let all = same + [new]
                lines.append([CGPoint(x: place, y: all.map(\.minY).min() ?? 0), CGPoint(x: place, y: all.map(\.maxY).max() ?? 0)])
            }
        }
        if y != nil {
            for (number, place) in down(new).enumerated() {
                let same = around.filter { (down($0)[number] - place).magnitude < 0.5 }
                guard !same.isEmpty else { continue }
                let all = same + [new]
                lines.append([CGPoint(x: all.map(\.minX).min() ?? 0, y: place), CGPoint(x: all.map(\.maxX).max() ?? 0, y: place)])
            }
        }
    }
}
