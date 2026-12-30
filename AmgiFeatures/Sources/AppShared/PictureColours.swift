//
//  PictureColours.swift
//  AppShared
//

package import CoreGraphics
package import Foundation
import ImageIO

/// The colours of a small picture, to tell words and lines on light paper from
/// a photo. At night the first turn light on dark, and the second stay.
package struct PictureColours: Sendable {
    package let width: Int, height: Int
    /// Red, green, blue and nothing.
    private let bytes: [UInt8]

    /// - Parameter width: in pixels. Its height follows from the picture.
    package init?(_ image: CGImage, width: Int) {
        guard image.width > 0, image.height > 0, width > 0 else { return nil }
        self.width = width
        height = max(Int((Double(width) * Double(image.height) / Double(image.width)).rounded()), 1)
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        guard height <= 8 * width, let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        // What can be seen through lies on white paper.
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(area)
        context.interpolationQuality = .high
        context.draw(image, in: area)
        guard let data = context.makeImage()?.dataProvider?.data as Data?, data.count >= width * height * 4 else { return nil }
        bytes = [UInt8](data.prefix(width * height * 4))
    }

    /// Whether what lies there is right as it is: a photo has many colours and
    /// no white edge, and a dark picture is dark already.
    /// - Parameter area: in shares of the width and height, from the upper
    ///   left corner.
    /// - Parameter fillsPage: a scanned page is a photo too, but one of paper.
    package func staysAtNight(in area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), fillsPage: Bool = false) -> Bool {
        func place(_ share: CGFloat, _ most: Int) -> Int { min(max(Int((share * CGFloat(most)).rounded()), 0), most) }
        let left = place(area.minX, width), right = place(area.maxX, width), top = place(area.minY, height), low = place(area.maxY, height)
        // Too small to say anything about it, such as a sign or a line.
        guard right - left >= 8, low - top >= 8 else { return false }
        var colours = [Int](repeating: 0, count: 4096), dark = 0, pale = 0, edge = 0, white = 0
        for row in top..<low {
            for column in left..<right {
                let start = (row * width + column) * 4
                let red = Int(bytes[start]), green = Int(bytes[start + 1]), blue = Int(bytes[start + 2])
                colours[red / 16 * 256 + green / 16 * 16 + blue / 16] += 1
                let light = 299 * red + 587 * green + 114 * blue, most = max(red, green, blue), least = min(red, green, blue)
                if light < 110_000 { dark += 1 } else if light > 165_000, most - least < 48 { pale += 1 }
                guard row == top || row == low - 1 || column == left || column == right - 1 else { continue }
                edge += 1
                if least > 225 { white += 1 }
            }
        }
        let all = (right - left) * (low - top)
        guard dark * 2 <= all else { return true }
        // Paper under a lamp is grey, and never the same grey twice.
        if fillsPage, pale * 10 > all * 6 { return false }
        // Words, lines and fields have few colours, however large they are.
        let common = colours.sorted(by: >).prefix(3).reduce(0, +)
        return common * 100 < all * 45 && white * 100 < edge * 60
    }

    /// The same for a file. What can't be read stays as it is.
    package static func staysAtNight(_ url: URL) -> Bool {
        // Drawings made of lines, which the system does not read as a picture.
        if url.pathExtension.lowercased() == "svg" { return false }
        let small: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 160,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, small as CFDictionary) else { return true }
        return PictureColours(image, width: min(image.width, 160))?.staysAtNight() ?? true
    }
}
