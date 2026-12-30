//
//  NightArtist.swift
//  SubjectsFeature
//

import AppShared
import CoreGraphics
import PDFKit
import Theme
import UIKit

/// White paper with dark words, drawn for the night. It needs no copy of a
/// file: everything is drawn as it is, and then turned.
enum NightArtist {
    /// Photos are as bright as a page would be, so a little less of them.
    private static let photo: CGFloat = 0.82

    /// Light and dark change places, but every colour stays the one it is: blue
    /// words are light blue then. White becomes the paper of the night, and
    /// black the words on it.
    static func turn(_ area: CGRect, in context: CGContext, _ draw: () -> Void) {
        let paper = PaperTint.night.color.brightness, words = PaperTint.night.color(of: WordTint.black).brightness
        context.saveGState()
        defer { context.restoreGState() }
        fill(area, 1, .normal, in: context)
        draw()
        fill(area, 1, .difference, in: context)
        context.setBlendMode(.color)
        context.beginTransparencyLayer(in: area, auxiliaryInfo: nil)
        fill(area, 1, .normal, in: context)
        draw()
        context.endTransparencyLayer()
        // From black and white to the two.
        fill(area, (words - paper) / (1 - paper), .multiply, in: context)
        fill(area, paper, .screen, in: context)
    }

    /// What stays as it is.
    static func keep(_ area: CGRect, dims: Bool, in context: CGContext, _ draw: () -> Void) {
        context.saveGState()
        defer { context.restoreGState() }
        fill(area, 1, .normal, in: context)
        draw()
        if dims { fill(area, photo, .multiply, in: context) }
    }

    /// A picture that someone put on a page.
    static func picture(_ picture: UIImage) -> UIImage {
        guard let image = picture.cgImage, let colours = PictureColours(image, width: min(image.width, 160)) else { return picture }
        let stays = colours.staysAtNight(), area = CGRect(origin: .zero, size: picture.size), format = UIGraphicsImageRendererFormat()
        format.scale = picture.scale
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: picture.size, format: format).image { renderer in
            let context = renderer.cgContext
            if stays { keep(area, dims: true, in: context) { picture.draw(in: area) } } else { turn(area, in: context) { picture.draw(in: area) } }
        }
    }

    /// - Parameter grey: from black to white.
    private static func fill(_ area: CGRect, _ grey: CGFloat, _ mode: CGBlendMode, in context: CGContext) {
        context.setBlendMode(mode)
        context.setFillColor(red: grey, green: grey, blue: grey, alpha: 1)
        context.fill(area)
        context.setBlendMode(.normal)
    }
}

private extension UIColor {
    /// Of a grey one.
    var brightness: CGFloat {
        var red: CGFloat = 0
        return getRed(&red, green: nil, blue: nil, alpha: nil) ? red : 0
    }
}

/// What stays as it is on a page at night.
enum NightParts: Equatable, Sendable {
    /// The page is dark already.
    case all
    /// Photos, and pictures that are dark already, in shares of the page from
    /// its upper left corner.
    case pictures([CGRect])

    static let nothing = NightParts.pictures([])
}

extension PDFPage {
    /// Looks at the page once, in a small picture of it.
    var nightParts: NightParts {
        guard !isDark else { return .all }
        // Signs and small drawings go with the words around them.
        let places = pageRef.map(PagePictures.places) ?? []
        let large = places.filter { $0.width * $0.height > 0.01 }
        let size = shownSize
        guard !large.isEmpty, size.width > 0, size.height > 0,
              let image = thumbnail(of: CGSize(width: 480, height: 480 * size.height / size.width), for: .cropBox).cgImage,
              let colours = PictureColours(image, width: 480) else { return .nothing }
        // A scanner can cut a page into strips.
        let isInStrips = large.filter { $0.width > 0.9 }.reduce(0) { $0 + $1.height } > 0.6
        return .pictures(large.filter { colours.staysAtNight(in: $0, fillsPage: $0.width * $0.height > 0.5 || isInStrips && $0.width > 0.9) })
    }
}

extension CGRect {
    /// From shares to their place.
    func scaled(to size: CGSize) -> CGRect {
        CGRect(x: minX * size.width, y: minY * size.height, width: width * size.width, height: height * size.height)
    }
}

/// Where the pictures of a page lie. The file says it, so nothing is guessed.
enum PagePictures {
    /// In shares of the page as it is seen, from its upper left corner.
    static func places(on page: CGPDFPage) -> [CGRect] {
        let box = page.getBoxRect(.cropBox), isTurned = page.rotationAngle % 180 != 0
        let size = isTurned ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return [] }
        let seen = CGRect(origin: .zero, size: size)
        let reader = PictureReader(page.getDrawingTransform(.cropBox, rect: seen, rotate: 0, preserveAspectRatio: true))
        let content: CGPDFContentStreamRef? = CGPDFContentStreamCreateWithPage(page)
        guard let content else { return [] }
        reader.read(content)
        CGPDFContentStreamRelease(content)
        return reader.found.compactMap { rect in
            let shown = rect.intersection(seen)
            guard !shown.isNull, !shown.isEmpty else { return nil }
            return CGRect(
                x: shown.minX / size.width, y: 1 - shown.maxY / size.height, width: shown.width / size.width, height: shown.height / size.height
            )
        }
    }
}

/// Goes through what a page draws and notes only the pictures. A picture is one
/// unit large, and what was set before it says where that is.
private final class PictureReader {
    private(set) var found: [CGRect] = []
    private var place: CGAffineTransform
    private var before: [CGAffineTransform] = []
    /// A drawing can be inside of another one, or by mistake inside of itself.
    private var depth = 0

    init(_ place: CGAffineTransform) { self.place = place }

    func read(_ content: CGPDFContentStreamRef) {
        let table: CGPDFOperatorTableRef? = CGPDFOperatorTableCreate()
        guard let table else { return }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in PictureReader.from(info)?.save() }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in PictureReader.from(info)?.restore() }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in PictureReader.from(info)?.move(scanner) }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in PictureReader.from(info)?.show(scanner) }
        CGPDFOperatorTableSetCallback(table, "EI") { _, info in PictureReader.from(info)?.note() }
        let scanner: CGPDFScannerRef? = CGPDFScannerCreate(content, table, Unmanaged.passUnretained(self).toOpaque())
        if let scanner {
            CGPDFScannerScan(scanner)
            CGPDFScannerRelease(scanner)
        }
        CGPDFOperatorTableRelease(table)
    }

    private static func from(_ info: UnsafeMutableRawPointer?) -> PictureReader? {
        info.map { Unmanaged<PictureReader>.fromOpaque($0).takeUnretainedValue() }
    }

    private func save() { before.append(place) }

    private func restore() { if let last = before.popLast() { place = last } }

    private func note() { found.append(CGRect(x: 0, y: 0, width: 1, height: 1).applying(place)) }

    /// The last number comes first.
    private func move(_ scanner: CGPDFScannerRef) {
        var numbers = [CGFloat](repeating: 0, count: 6)
        for index in (0..<6).reversed() {
            var number: CGPDFReal = 0
            guard CGPDFScannerPopNumber(scanner, &number) else { return }
            numbers[index] = number
        }
        place = Self.transform(numbers).concatenating(place)
    }

    private static func transform(_ numbers: [CGFloat]) -> CGAffineTransform {
        CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5])
    }

    private func show(_ scanner: CGPDFScannerRef) {
        var name: UnsafePointer<CChar>?
        let content: CGPDFContentStreamRef? = CGPDFScannerGetContentStream(scanner)
        guard CGPDFScannerPopName(scanner, &name), let name, let content else { return }
        let object: CGPDFObjectRef? = CGPDFContentStreamGetResource(content, "XObject", name)
        var stream: CGPDFStreamRef?, kind: UnsafePointer<CChar>?
        guard let object, CGPDFObjectGetValue(object, .stream, &stream), let stream else { return }
        let look: CGPDFDictionaryRef? = CGPDFStreamGetDictionary(stream)
        guard let look, CGPDFDictionaryGetName(look, "Subtype", &kind), let kind else { return }
        switch String(cString: kind) {
        case "Image": note()
        case "Form": open(stream, look, in: content)
        default: break
        }
    }

    /// A drawing of its own, with its own place on the page.
    private func open(_ stream: CGPDFStreamRef, _ look: CGPDFDictionaryRef, in content: CGPDFContentStreamRef) {
        var resources: CGPDFDictionaryRef?
        // Without names of its own there is no picture in it that can be found.
        guard depth < 6, CGPDFDictionaryGetDictionary(look, "Resources", &resources), let resources else { return }
        let old = (place, before)
        depth += 1
        defer {
            depth -= 1
            (place, before) = old
        }
        var numbers: CGPDFArrayRef?
        if CGPDFDictionaryGetArray(look, "Matrix", &numbers), let numbers, CGPDFArrayGetCount(numbers) == 6 {
            place = Self.transform((0..<6).map { index in
                var number: CGPDFReal = 0
                return CGPDFArrayGetNumber(numbers, index, &number) ? number : 0
            }).concatenating(place)
        }
        let inner: CGPDFContentStreamRef? = CGPDFContentStreamCreateWithStream(stream, resources, content)
        guard let inner else { return }
        read(inner)
        CGPDFContentStreamRelease(inner)
    }
}
