//
//  DocumentExport.swift
//  SubjectsFeature
//

import Foundation
import PDFKit
import PencilKit
import Theme
import UIKit

/// Makes a new PDF of a document with everything written on it. Runs away from
/// the main thread, so it takes data only and no open drawings.
struct DocumentExport: Sendable {
    struct Page: Sendable {
        /// `nil` for handwriting without a document below it.
        var slide: Int?
        var size: CGSize
        var ink: Data?
        /// Marks of derivations, at the end of their formula.
        var marks: [(number: Int, at: CGPoint)] = []
        /// The formula on top of a derivation.
        var formula: Formula?
    }

    struct Formula: Sendable {
        var page: Int
        var rect: CGRect
        var title: String
    }

    var document: URL?
    var name: String
    var pages: [Page]

    /// A sheet of A4, 1000 wide.
    static let sheet = CGSize(width: 1000, height: 1414)
    /// One point on paper in the new PDF: slides keep a usual size.
    private static let scale: CGFloat = 0.72
    private static let margin: CGFloat = 60

    func write(to folder: URL = .temporaryDirectory) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(name).pdf")
        let source = document.flatMap { PDFDocument(url: $0) }
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: Self.sheet)).writePDF(to: url) { context in
            for page in pages {
                // The pictures of a hundred pages at once would not fit into memory.
                autoreleasepool {
                    if let slide = page.slide {
                        draw(page, on: source?.page(at: slide), in: context)
                    } else {
                        drawSheets(page, source: source, in: context)
                    }
                }
            }
        }
        return url
    }

    private func begin(_ size: CGSize, in context: UIGraphicsPDFRendererContext) -> CGContext {
        let size = CGSize(width: size.width * Self.scale, height: size.height * Self.scale)
        context.beginPage(withBounds: CGRect(origin: .zero, size: size), pageInfo: [:])
        context.cgContext.scaleBy(x: Self.scale, y: Self.scale)
        return context.cgContext
    }

    private func draw(_ page: Page, on slide: PDFPage?, in context: UIGraphicsPDFRendererContext) {
        let paper = begin(page.size, in: context)
        slide?.drawOnPaper(paper)
        if let drawing = drawing(page.ink) { draw(drawing, from: CGRect(origin: .zero, size: page.size), at: .zero) }
        for mark in page.marks { draw(mark.number, at: mark.at) }
    }

    /// Handwriting on as many sheets as it needs, below its formula if it
    /// belongs to one.
    private func drawSheets(_ page: Page, source: PDFDocument?, in context: UIGraphicsPDFRendererContext) {
        let paper = begin(Self.sheet, in: context)
        var top = Self.margin
        // The paper beside a slide is narrower than a sheet: keep its left edge.
        var left: CGFloat = 0
        if let formula = page.formula {
            top = draw(formula, of: source, on: paper)
            left = Self.margin / 2
        }

        guard let drawing = drawing(page.ink) else { return }
        var from: CGFloat = 0
        while from < drawing.bounds.maxY {
            // A line of writing is not cut in two where that can be avoided.
            let end = breakPoint(in: drawing, from: from, to: from + Self.sheet.height - top - Self.margin)
            draw(drawing, from: CGRect(x: 0, y: from, width: Self.sheet.width - left, height: end - from), at: CGPoint(x: left, y: top))
            from = end
            if from < drawing.bounds.maxY {
                _ = begin(Self.sheet, in: context)
                top = Self.margin
            }
        }
    }

    /// Returns where the writing below it may start.
    private func draw(_ formula: Formula, of source: PDFDocument?, on paper: CGContext) -> CGFloat {
        formula.title.draw(
            at: CGPoint(x: Self.margin, y: 36),
            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24), .foregroundColor: UIColor.black]
        )
        let top: CGFloat = 90
        guard let slide = source?.page(at: formula.page), formula.rect.width > 0, formula.rect.height > 0 else { return top }
        // At most half of the sheet, also when a whole page was circled.
        let scale = min((Self.sheet.width - 2 * Self.margin) / formula.rect.width, Self.sheet.height / 2 / formula.rect.height, 1.3)
        let size = CGSize(width: formula.rect.width * scale, height: formula.rect.height * scale)
        paper.saveGState()
        paper.clip(to: CGRect(x: Self.margin, y: top, width: size.width, height: size.height))
        paper.translateBy(x: Self.margin, y: top)
        paper.scaleBy(x: scale, y: scale)
        paper.translateBy(x: -formula.rect.minX, y: -formula.rect.minY)
        slide.drawOnPaper(paper)
        paper.restoreGState()
        return top + size.height + 30
    }

    /// The lowest height up to `limit` that no stroke crosses.
    private func breakPoint(in drawing: PKDrawing, from start: CGFloat, to limit: CGFloat) -> CGFloat {
        guard drawing.bounds.maxY > limit else { return limit }
        var end = limit
        for stroke in drawing.strokes.map(\.renderBounds).sorted(by: { $0.minY > $1.minY })
        where stroke.minY < end && stroke.maxY > end {
            end = stroke.minY
        }
        // One very tall stroke: cut it rather than leave the sheet empty.
        return end > start + (limit - start) / 3 ? end : limit
    }

    private func drawing(_ data: Data?) -> PKDrawing? {
        guard let data, let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        return drawing
    }

    /// Only the part with ink on it, to keep the file small, and never more
    /// than one sheet in one picture: a very long one can't be made.
    private func draw(_ drawing: PKDrawing, from rect: CGRect, at origin: CGPoint) {
        let part = rect.intersection(drawing.bounds.insetBy(dx: -8, dy: -8))
        guard !part.isNull, part.width > 0, part.height > 0 else { return }
        var strip = CGRect(x: part.minX, y: part.minY, width: part.width, height: 0)
        while part.maxY - strip.maxY > 0.5 {
            strip = CGRect(x: part.minX, y: strip.maxY, width: part.width, height: min(Self.sheet.height, part.maxY - strip.maxY))
            autoreleasepool {
                drawing.picture(of: strip, scale: 3)
                    .draw(in: strip.offsetBy(dx: origin.x - rect.minX, dy: origin.y - rect.minY))
            }
        }
    }

    private func draw(_ number: Int, at center: CGPoint) {
        let circle = CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)
        UIColor.systemBlue.setFill()
        UIBezierPath(ovalIn: circle).fill()
        let text = "\(number)" as NSString
        let style: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 16), .foregroundColor: UIColor.white]
        let size = text.size(withAttributes: style)
        text.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), withAttributes: style)
    }
}

extension DocumentModel {
    /// The slides with their writing; the derivations of a slide follow it.
    func makeExport() -> DocumentExport {
        var pages: [DocumentExport.Page] = []
        let derivations = Dictionary(grouping: index.sortedDerivations, by: \.page)
        for (number, paper) in layout.pages.enumerated() {
            let own = derivations[number] ?? []
            pages.append(DocumentExport.Page(
                slide: number, size: paper.size, ink: data(for: .page(number)),
                marks: own.map {
                    (index.number(of: $0), CGPoint(x: min($0.rect.maxX + 20, paper.width - 15), y: max($0.rect.midY, 15)))
                }
            ))
            for derivation in own {
                let title = L("\(self.title(of: derivation)) \(index.number(of: derivation)), page \(number + 1)")
                pages.append(DocumentExport.Page(
                    slide: nil, size: DocumentExport.sheet, ink: data(for: .derivation(derivation.id)),
                    formula: DocumentExport.Formula(page: number, rect: derivation.rect, title: title)
                ))
            }
        }
        return DocumentExport(document: file.url, name: L("\(file.name) with notes"), pages: pages)
    }

    func export() async throws -> URL {
        let job = makeExport()
        return try await Task.detached(priority: .userInitiated) { try job.write() }.value
    }

    private func data(for key: InkKey) -> Data? {
        let drawing = drawing(for: key)
        return drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
    }
}
