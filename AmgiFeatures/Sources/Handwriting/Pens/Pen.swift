//
//  Pen.swift
//  Handwriting
//

package import Foundation
package import PencilKit
import Theme
import UIKit

/// One pen of the bar: what kind it is, its colour and how thick it writes.
package struct Pen: Codable, Hashable, Identifiable, Sendable {
    package enum Kind: String, CaseIterable, Codable, Identifiable, Sendable {
        case ball, fine, fountain, pencil, marker, brush

        package var id: Self { self }

        package var title: String {
            switch self {
            case .ball: L("Ball Pen")
            case .fine: L("Fine Pen")
            case .fountain: L("Fountain Pen")
            case .pencil: L("Pencil")
            case .marker: L("Highlighter")
            case .brush: L("Brush")
            }
        }

        /// From the thinnest to the thickest line. The thinnest is as thin as
        /// PencilKit can draw it.
        package var widths: ClosedRange<Double> { Self.widths[self] ?? 1...12 }

        private static let widths: [Self: ClosedRange<Double>] = Dictionary(uniqueKeysWithValues: allCases.map { kind in
            let most: Double = switch kind {
            case .ball, .fine: 12
            case .fountain: 14
            case .pencil: 16
            case .marker: 48
            case .brush: 40
            }
            let valid = kind.ink.validWidthRange, least = Double(valid.lowerBound)
            return (kind, least...max(min(most, Double(valid.upperBound)), least))
        })

        package var usualWidth: Double {
            switch self {
            case .ball, .fine: 3
            case .fountain: 4.5
            case .pencil: 4
            case .marker: 22
            case .brush: 16
            }
        }

        package var colours: [PenColour] { self == .marker ? PenColour.lights : PenColour.inks }

        fileprivate var ink: PKInkingTool.InkType {
            switch self {
            case .ball: .pen
            case .fine: .monoline
            case .fountain: .fountainPen
            case .pencil: .pencil
            case .marker: .marker
            case .brush: .watercolor
            }
        }
    }

    package let id: UUID
    package private(set) var kind: Kind
    /// `RRGGBB`
    package var colour: String
    package var width: Double

    package init(_ kind: Kind, _ colour: PenColour, width: Double? = nil) {
        id = UUID()
        self.kind = kind
        self.colour = colour.hex
        self.width = width ?? kind.usualWidth
    }

    /// The same pen a second time.
    package init(like other: Pen) {
        id = UUID()
        kind = other.kind
        colour = other.colour
        width = other.width
    }

    /// Black, blue and red to write, a pencil to sketch, yellow to mark.
    package static var usual: [Pen] {
        [Pen(.ball, .black), Pen(.ball, .blue), Pen(.ball, .red), Pen(.pencil, .grey), Pen(.marker, .yellow)]
    }

    /// Another kind keeps the colour, unless it is made for other colours: a
    /// black highlighter hides what it marks.
    package mutating func become(_ new: Kind) {
        guard new != kind else { return }
        if (new == .marker) != (kind == .marker) { colour = new.colours[0].hex }
        kind = new
        width = new.usualWidth
    }

    package var uiColor: UIColor { UIColor(amgiHex: colour) ?? .black }

    package var tool: PKInkingTool {
        let valid = kind.ink.validWidthRange
        return PKInkingTool(
            kind.ink, color: kind == .marker ? uiColor.withAlphaComponent(0.8) : uiColor,
            width: min(max(width, valid.lowerBound), valid.upperBound)
        )
    }

    /// On dark paper PencilKit draws dark ink light.
    package func shown(onDark isDark: Bool) -> UIColor {
        isDark ? PKInkingTool.convertColor(uiColor, from: .light, to: .dark) : uiColor
    }

    /// For someone who doesn't see it.
    package var name: String {
        let known = (PenColour.inks + PenColour.lights).first { $0.hex == colour }
        return known.map { "\(kind.title), \($0.name)" } ?? kind.title
    }
}

/// The colours that are one tap away.
package struct PenColour: Hashable, Identifiable, Sendable {
    package let hex: String
    package let name: String

    package var id: String { hex }

    package static let black = PenColour(hex: "000000", name: L("Black"))
    package static let blue = PenColour(hex: "1F5FD6", name: L("Blue"))
    package static let red = PenColour(hex: "D92B2B", name: L("Red"))
    package static let green = PenColour(hex: "1E8E3E", name: L("Green"))
    package static let orange = PenColour(hex: "E8710A", name: L("Orange"))
    package static let purple = PenColour(hex: "8435C7", name: L("Purple"))
    package static let pink = PenColour(hex: "D6307F", name: L("Pink"))
    package static let teal = PenColour(hex: "0E8A93", name: L("Teal"))
    package static let brown = PenColour(hex: "8A5A2B", name: L("Brown"))
    package static let grey = PenColour(hex: "6B6F7A", name: L("Grey"))
    package static let inks = [black, blue, red, green, orange, purple, pink, teal, brown, grey]

    package static let yellow = PenColour(hex: "FFE100", name: L("Yellow"))
    package static let lights = [
        yellow, PenColour(hex: "7DEB8F", name: L("Light Green")), PenColour(hex: "7CCBFF", name: L("Light Blue")),
        PenColour(hex: "FF9ACB", name: L("Light Pink")), PenColour(hex: "FFB65C", name: L("Light Orange")),
    ]
}

/// What the eraser takes away.
package struct Eraser: Codable, Hashable, Sendable {
    package static let widths = 8.0...80.0

    /// The whole line, or only where it touches.
    package var takesLines = true
    package var width = 24.0
    /// Afterwards the last pen is in the hand again.
    package var givesBackPen = false

    package init() {}

    package var tool: PKEraserTool {
        takesLines ? PKEraserTool(.vector) : PKEraserTool(.fixedWidthBitmap, width: width)
    }
}
