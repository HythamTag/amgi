//
//  PageRenderer.swift
//  SubjectsFeature
//

import PDFKit
import UIKit

extension PDFPage {
    /// The size a reader sees, with the page's rotation.
    var shownSize: CGSize {
        let box = bounds(for: .cropBox).size
        return rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
    }

    /// Draws the page in the coordinates of `PaperLayout`, from its top left
    /// corner. Text and lines stay what they are when the target is a PDF.
    func drawOnPaper(_ context: CGContext) {
        let size = shownSize
        guard size.width > 0, size.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let scale = PaperLayout.pageWidth / size.width
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: 0, y: -size.height)
        draw(with: .cropBox, to: context)
    }

    /// Where a stretch of text lies on paper; `nil` on a rotated page.
    func paperRect(_ rect: CGRect) -> CGRect? {
        let box = bounds(for: .cropBox)
        guard rotation % 360 == 0, box.width > 0 else { return nil }
        let scale = PaperLayout.pageWidth / box.width
        return CGRect(
            x: (rect.minX - box.minX) * scale, y: (box.maxY - rect.maxY) * scale,
            width: rect.width * scale, height: rect.height * scale
        )
    }
}

/// Draws pages away from the main thread, with its own copy of the document.
actor PageRenderer {
    private let document: PDFDocument?

    init(url: URL) {
        document = PDFDocument(url: url)
    }

    /// A part of a page, `pixels` wide. The whole page without a `region`.
    func image(page index: Int, region: CGRect? = nil, pixels: CGFloat) -> UIImage? {
        guard !Task.isCancelled, let page = document?.page(at: index) else { return nil }
        let region = region ?? CGRect(origin: .zero, size: PaperLayout.slide(for: page.shownSize))
        guard region.width >= 1, region.height >= 1, pixels >= 1 else { return nil }
        let scale = pixels / region.width
        let size = CGSize(width: pixels.rounded(.up), height: (region.height * scale).rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.scaleBy(x: scale, y: scale)
            context.cgContext.translateBy(x: -region.minX, y: -region.minY)
            page.drawOnPaper(context.cgContext)
        }
    }
}
