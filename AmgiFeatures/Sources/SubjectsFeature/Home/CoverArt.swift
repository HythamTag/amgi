//
//  CoverArt.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import SwiftUI
import Theme

/// Fine lines printed on the cover of a folder. Every folder keeps its own.
struct CoverArt: View {
    enum Kind: CaseIterable, Hashable {
        case waves, orbits, net, ground, rings

        /// The same name has the same picture, on every start of the app.
        init(_ name: String) {
            let sum = name.lowercased().unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
            self = Self.allCases[sum % Self.allCases.count]
        }
    }

    let kind: Kind

    var body: some View {
        Canvas { context, size in
            let lines = GraphicsContext.Shading.color(BookLook.print.opacity(0.34))
            let dots = GraphicsContext.Shading.color(BookLook.print.opacity(0.5))
            context.stroke(Self.lines(kind, in: size), with: lines, lineWidth: 1.1)
            context.fill(Self.dots(kind, in: size), with: dots)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    static func lines(_ kind: Kind, in size: CGSize) -> Path {
        switch kind {
        case .waves: waves(size)
        case .orbits: orbits(size)
        case .net: net(size)
        case .ground: ground(size)
        case .rings: rings(size)
        }
    }

    static func dots(_ kind: Kind, in size: CGSize) -> Path {
        var path = Path()
        switch kind {
        case .net:
            for (x, ys) in columns {
                for y in ys { path.addEllipse(in: circle(x * size.width, y * size.height, size.width * 0.028)) }
            }
        case .orbits:
            for (angle, distance) in [(200.0, 0.27), (250, 0.52), (170, 0.70), (285, 0.78)] {
                let radians = angle * .pi / 180
                path.addEllipse(in: circle(
                    size.width * (0.78 + cos(radians) * distance), size.height * 0.74 + sin(radians) * size.width * distance, size.width * 0.022
                ))
            }
        case .waves, .ground, .rings: break
        }
        return path
    }

    // MARK: Pictures

    private static let columns: [(x: CGFloat, ys: [CGFloat])] = [
        (0.18, [0.62, 0.78, 0.94]), (0.45, [0.54, 0.70, 0.86]), (0.72, [0.62, 0.78, 0.94]), (0.95, [0.70, 0.86]),
    ]

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGRect {
        CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
    }

    /// Hills behind hills, such as the values of a function.
    private static func waves(_ size: CGSize) -> Path {
        var path = Path()
        for row in 0..<13 {
            let line = CGFloat(row), high = 0.30 + 0.014 * line
            for x in stride(from: 0, through: size.width + 8, by: 6) {
                let part = x / max(size.width, 1)
                let large = exp(-pow(part - 0.62, 2) / 0.035) * high
                let small = exp(-pow(part - 0.2, 2) / 0.02) * 0.13
                let point = CGPoint(x: x, y: size.height * (0.98 - line * 0.052 - large - small))
                if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }

    private static func orbits(_ size: CGSize) -> Path {
        var path = Path()
        for ring in 0..<11 {
            path.addEllipse(in: circle(size.width * 0.78, size.height * 0.74, 10 + CGFloat(ring) * size.width * 0.085))
        }
        return path
    }

    /// Points in columns, each one connected with all of the next column.
    private static func net(_ size: CGSize) -> Path {
        var path = Path()
        for (from, to) in zip(columns, columns.dropFirst()) {
            for start in from.ys {
                for end in to.ys {
                    path.move(to: CGPoint(x: from.x * size.width, y: start * size.height))
                    path.addLine(to: CGPoint(x: to.x * size.width, y: end * size.height))
                }
            }
        }
        return path
    }

    /// A floor that goes to the horizon, with something round above it.
    private static func ground(_ size: CGSize) -> Path {
        var path = Path()
        for row in 0..<12 {
            let y = size.height * (0.60 + pow(CGFloat(row) / 11, 2) * 0.42)
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
        }
        for column in -9...9 {
            let side = CGFloat(column) * size.width
            path.move(to: CGPoint(x: size.width / 2 + side * 0.05, y: size.height * 0.60))
            path.addLine(to: CGPoint(x: size.width / 2 + side * 0.28, y: size.height * 1.02))
        }
        path.addEllipse(in: circle(size.width * 0.7, size.height * 0.47, size.width * 0.085))
        return path
    }

    /// Two stones in the water.
    private static func rings(_ size: CGSize) -> Path {
        var path = Path()
        for ring in 1..<9 {
            let radius = CGFloat(ring) * size.width * 0.07
            path.addEllipse(in: circle(size.width * 0.3, size.height * 0.92, radius))
            path.addEllipse(in: circle(size.width * 0.82, size.height * 0.66, radius))
        }
        return path
    }
}
