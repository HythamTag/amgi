//
//  PaperTint.swift
//  Theme
//

public import Foundation

/// The colour of a sheet of paper. Like real paper it stays the same in every
/// theme; what is printed on it follows from it.
public struct PaperTint: Hashable, Sendable, Codable {
    /// `RRGGBB`
    public let hex: String

    /// What can't be read as a colour is white.
    public init(hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        self.hex = digits.count == 6 && UInt32(digits, radix: 16) != nil ? digits : "FFFFFF"
    }

    public static let white = PaperTint(hex: "FFFFFF")
    public static let cream = PaperTint(hex: "FFF8E7")
    public static let grey = PaperTint(hex: "ECEEF2")
    public static let blue = PaperTint(hex: "E8F0FE")
    public static let green = PaperTint(hex: "E6F4E8")
    public static let pink = PaperTint(hex: "FDEBEF")
    public static let black = PaperTint(hex: "1C1C1E")
    /// How every paper looks on the screen at night. Nobody chooses it for a
    /// page, so what has this colour is never a file or a print.
    public static let night = PaperTint(hex: "1E1E1E")
    /// A box on that paper. It has to stand out from it.
    public static let nightBox = PaperTint(hex: "2C2C2E")

    public static let presets: [PaperTint] = [.white, .cream, .grey, .blue, .green, .pink, .black]

    /// Sticky notes are stronger than paper, so that they stand out on it.
    public static let yellowNote = PaperTint(hex: "FFE27A")
    public static let blueNote = PaperTint(hex: "BFDDFF")
    public static let greenNote = PaperTint(hex: "C6EFC4")
    public static let pinkNote = PaperTint(hex: "FFCDDA")
    public static let orangeNote = PaperTint(hex: "FFD3A1")

    public static let notes: [PaperTint] = [.yellowNote, .blueNote, .greenNote, .pinkNote, .orangeNote]

    /// Ink is drawn light on dark paper.
    public var isDark: Bool {
        let value = UInt32(hex, radix: 16) ?? 0xFFFFFF
        let red = Double(value >> 16 & 0xFF), green = Double(value >> 8 & 0xFF), blue = Double(value & 0xFF)
        return (0.299 * red + 0.587 * green + 0.114 * blue) / 255 < 0.45
    }

    /// Blue lines look cold on yellow paper.
    private var isWarm: Bool {
        let value = UInt32(hex, radix: 16) ?? 0xFFFFFF, red = Int(value >> 16 & 0xFF), green = Int(value >> 8 & 0xFF), blue = Int(value & 0xFF)
        return red - blue > 12 && green > blue
    }

    public init(from decoder: any Decoder) throws {
        self.init(hex: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

/// What is printed on paper, from hardly to clearly visible.
public enum PaperInk: CaseIterable, Hashable, Sendable {
    /// Between two lines.
    case fine
    /// The lines to write on.
    case line
    /// The frame of a template.
    case strong
    /// The line beside the text.
    case margin
    /// Words of a template.
    case word
    case wrong, right
}

/// The colours of typed words: black, and those of the pens.
public enum WordTint: String, CaseIterable, Codable, Sendable {
    case black, blue, red, green
}

#if canImport(UIKit)
public import UIKit

extension PaperTint {
    public init(_ color: UIColor) {
        self.init(hex: color.amgiHexString())
    }

    public var color: UIColor { UIColor(amgiHex: hex) ?? .white }

    public func color(of ink: PaperInk) -> UIColor {
        let base = isDark ? "FFFFFF" : isWarm ? "4A3822" : "1F3A6E"
        let hex = switch ink {
        case .fine: base + (isDark ? "18" : "1F")
        case .line: base + (isDark ? "33" : "3D")
        case .strong: isDark ? "8FB4FFB3" : isWarm ? "8A5A2B80" : "2F6FE08C"
        case .margin: isDark ? "FF8A80B3" : "E0484899"
        case .word: base + (isDark ? "B3" : "A6")
        case .wrong: isDark ? "FF8A80" : "C93C37"
        case .right: isDark ? "6FCF8A" : "2C8443"
        }
        return UIColor(amgiHex: hex) ?? .gray
    }

    /// On dark paper black words are white, as black ink is.
    public func color(of words: WordTint) -> UIColor {
        let hex = switch words {
        // Pure white on black would be hard on the eyes.
        case .black: self == .night ? "E3E3E3" : isDark ? "F2F2F4" : "1C1C1E"
        case .blue: isDark ? "7FB0FF" : "0B4DB3"
        case .red: isDark ? "FF8A80" : "C62019"
        case .green: isDark ? "6FCF8A" : "1E7A35"
        }
        return UIColor(amgiHex: hex) ?? .gray
    }
}
#endif
