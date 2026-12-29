//
//  FormulaPictures.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import UIKit

/// Formulas between words, in the colour of the words.
final class FormulaPictures: Sendable {
    static let shared = FormulaPictures()

    /// Safe to use from every thread.
    private nonisolated(unsafe) let pictures = NSCache<NSString, UIImage>()

    private init() { pictures.totalCostLimit = 40_000_000 }

    /// The files are new ones.
    func forget() { pictures.removeAllObjects() }

    /// `size` in points, with `pixels` for each of them.
    func picture(at url: URL, size: CGSize, colour: UIColor, pixels: CGFloat) -> UIImage? {
        guard size.width >= 1, size.height >= 1 else { return nil }
        let name = "\(url.path)|\(colour.cgColor.components ?? [])|\(Int(size.width))|\(pixels)" as NSString
        if let picture = pictures.object(forKey: name) { return picture }
        guard let page = CGPDFDocument(url as CFURL)?.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = pixels
        format.opaque = false
        format.preferredRange = .standard
        let bounds = CGRect(origin: .zero, size: size)
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let canvas = context.cgContext
            canvas.saveGState()
            canvas.translateBy(x: 0, y: size.height)
            canvas.scaleBy(x: size.width / box.width, y: -size.height / box.height)
            canvas.translateBy(x: -box.minX, y: -box.minY)
            canvas.drawPDFPage(page)
            canvas.restoreGState()
            // The formula is black. Only where it is comes the colour.
            colour.setFill()
            context.fill(bounds, blendMode: .sourceIn)
        }
        pictures.setObject(picture, forKey: name, cost: Int(size.width * size.height * pixels * pixels) * 4)
        return picture
    }
}

/// A formula among typed letters.
final class FormulaAttachment: NSTextAttachment {
    let formula: TypedText.Formula

    init(_ formula: TypedText.Formula, size: CGFloat, look: TypedLook) {
        self.formula = formula
        super.init(data: nil, ofType: nil)
        guard formula.size.width > 0 else { return }
        // Never wider than the words.
        let factor = min(size / FormulaPage.size, look.width / formula.size.width) * look.scale
        bounds = CGRect(
            x: 0, y: -formula.depth * factor, width: formula.size.width * factor, height: formula.size.height * factor
        )
        guard let folder = look.folder else { return }
        image = FormulaPictures.shared.picture(at: folder.appending(path: formula.file), size: bounds.size, colour: look.colour, pixels: look.pixels)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
