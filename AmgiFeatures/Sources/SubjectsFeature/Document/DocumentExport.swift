//
//  DocumentExport.swift
//  SubjectsFeature
//

import Foundation
import PDFKit
import PencilKit
import Theme
import UIKit

/// Makes a new PDF of a document or notebook with everything written on it.
/// Runs away from the main thread, so it takes data only and no open drawings.
struct DocumentExport: Sendable {
    struct Page: Sendable {
        /// `nil` for a derivation: it is on white paper.
        var look: PageLook?
        /// With the extra paper below.
        var size: CGSize
        /// Of a board only the part with something on it, and of a PDF also the
        /// paper beside its slide.
        var region: CGRect?
        var ink: Data?
        /// Marks of derivations, at the end of their formula.
        var marks: [(number: Int, at: CGPoint)] = []
        /// The formula on top of a derivation.
        var formula: Formula?
    }

    struct Formula: Sendable {
        var look: PageLook
        var ink: Data?
        var rect: CGRect
        var title: String
    }

    var name: String
    var pages: [Page]

    /// A sheet of A4, 1000 wide.
    static let sheet = CGSize(width: PaperLayout.pageWidth, height: NotebookPage.sheetHeight)
    /// One point on paper in the new PDF: slides keep a usual size.
    private static let scale: CGFloat = 0.72
    private static let margin: CGFloat = 60

    func file() async throws -> URL {
        try await Task.detached(priority: .userInitiated) { try write() }.value
    }

    func write(to folder: URL = .temporaryDirectory) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(name).pdf")
        let artist = PageArtist()
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: Self.sheet)).writePDF(to: url) { context in
            for page in pages {
                // The pictures of a hundred pages at once would not fit into memory.
                autoreleasepool {
                    if let look = page.look, page.region != nil || !isTooLong(look) {
                        draw(page, on: look, by: artist, in: context)
                    } else {
                        drawSheets(page, by: artist, in: context)
                    }
                }
            }
        }
        return url
    }

    /// A page of paper can be as long as someone writes. It is cut into sheets.
    private func isTooLong(_ look: PageLook) -> Bool {
        if case .paper = look.base { look.size.height > Self.sheet.height * 1.5 } else { false }
    }

    private func begin(_ size: CGSize, in context: UIGraphicsPDFRendererContext) -> CGContext {
        // Longer than 200 inches a page of a PDF can't be.
        let scale = min(Self.scale, 14_000 / max(size.width, size.height, 1))
        let size = CGSize(width: size.width * scale, height: size.height * scale)
        context.beginPage(withBounds: CGRect(origin: .zero, size: size), pageInfo: [:])
        context.cgContext.scaleBy(x: scale, y: scale)
        return context.cgContext
    }

    private func draw(_ page: Page, on look: PageLook, by artist: PageArtist, in context: UIGraphicsPDFRendererContext) {
        let region = page.region ?? CGRect(origin: .zero, size: page.size)
        let paper = begin(region.size, in: context)
        paper.translateBy(x: -region.minX, y: -region.minY)
        artist.draw(look, in: paper, visible: page.region)
        if let drawing = drawing(page.ink) { draw(drawing, from: region, at: region.origin, isDark: look.tint.isDark) }
        for mark in page.marks { draw(mark.number, at: mark.at) }
    }

    /// Handwriting on as many sheets as it needs, below its formula if it
    /// belongs to one.
    private func drawSheets(_ page: Page, by artist: PageArtist, in context: UIGraphicsPDFRendererContext) {
        let paper = begin(Self.sheet, in: context)
        // Printed lines go on from sheet to sheet, so they need no margin.
        let margin = page.look == nil ? Self.margin : 0
        var top = margin
        // The paper beside a slide is narrower than a sheet: keep its left edge.
        var left: CGFloat = 0
        if let formula = page.formula {
            top = draw(formula, by: artist, on: paper)
            left = Self.margin / 2
        }

        let drawing = drawing(page.ink)
        let last = max(drawing?.bounds.maxY ?? 0, page.look?.items.map(\.shownRect.maxY).max() ?? 0)
        var from: CGFloat = 0
        var marks = page.marks
        while true {
            // A line of writing is not cut in two where that can be avoided.
            let limit = from + Self.sheet.height - top - margin
            let things = (page.look?.items.map(\.shownRect) ?? []) + (drawing?.strokes.map(\.renderBounds) ?? [])
            let end = breakPoint(in: things, from: from, to: limit)
            if let look = page.look { drawPaper(look, from: from, by: artist, on: paper) }
            if let drawing {
                draw(
                    drawing, from: CGRect(x: 0, y: from, width: Self.sheet.width - left, height: end - from),
                    at: CGPoint(x: left, y: top), isDark: page.look?.tint.isDark == true
                )
            }
            for mark in marks where mark.at.y < end { draw(mark.number, at: CGPoint(x: mark.at.x, y: mark.at.y - from + top)) }
            marks.removeAll { $0.at.y < end }
            guard end < last else { return }
            from = end
            _ = begin(Self.sheet, in: context)
            top = margin
        }
    }

    /// The part of a long paper that starts at the height `from`.
    private func drawPaper(_ look: PageLook, from: CGFloat, by artist: PageArtist, on paper: CGContext) {
        paper.saveGState()
        paper.translateBy(x: 0, y: -from)
        let sheet = CGRect(x: 0, y: from, width: Self.sheet.width, height: Self.sheet.height)
        var long = look
        long.size.height = max(look.size.height, sheet.maxY)
        artist.draw(long, in: paper, visible: sheet)
        paper.restoreGState()
    }

    /// Returns where the writing below it may start.
    private func draw(_ formula: Formula, by artist: PageArtist, on paper: CGContext) -> CGFloat {
        formula.title.draw(
            at: CGPoint(x: Self.margin, y: 36),
            withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24), .foregroundColor: UIColor.black]
        )
        let top: CGFloat = 90
        guard formula.rect.width > 0, formula.rect.height > 0 else { return top }
        // At most half of the sheet, also when a whole page was circled.
        let scale = min((Self.sheet.width - 2 * Self.margin) / formula.rect.width, Self.sheet.height / 2 / formula.rect.height, 1.3)
        let size = CGSize(width: formula.rect.width * scale, height: formula.rect.height * scale)
        paper.saveGState()
        paper.clip(to: CGRect(x: Self.margin, y: top, width: size.width, height: size.height))
        paper.translateBy(x: Self.margin, y: top)
        paper.scaleBy(x: scale, y: scale)
        paper.translateBy(x: -formula.rect.minX, y: -formula.rect.minY)
        artist.draw(formula.look, in: paper, visible: formula.rect)
        if let drawing = drawing(formula.ink) {
            draw(drawing, from: formula.rect, at: formula.rect.origin, isDark: formula.look.tint.isDark)
        }
        paper.restoreGState()
        return top + size.height + 30
    }

    /// The lowest height up to `limit` that nothing crosses.
    private func breakPoint(in things: [CGRect], from start: CGFloat, to limit: CGFloat) -> CGFloat {
        var end = limit
        for thing in things.sorted(by: { $0.minY > $1.minY }) where thing.minY < end && thing.maxY > end { end = thing.minY }
        // Something very tall: cut it rather than leave the sheet empty.
        return end > start + (limit - start) / 3 ? end : limit
    }

    private func drawing(_ data: Data?) -> PKDrawing? {
        guard let data, let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        return drawing
    }

    /// Only the part with ink on it, to keep the file small, and never more
    /// than one sheet in one picture: a very long one can't be made.
    private func draw(_ drawing: PKDrawing, from rect: CGRect, at origin: CGPoint, isDark: Bool) {
        let part = rect.intersection(drawing.bounds.insetBy(dx: -8, dy: -8))
        guard !part.isNull, part.width > 0, part.height > 0 else { return }
        let most = Self.sheet.height
        for y in stride(from: part.minY, to: part.maxY - 0.5, by: most) {
            for x in stride(from: part.minX, to: part.maxX - 0.5, by: most) {
                let piece = CGRect(x: x, y: y, width: min(most, part.maxX - x), height: min(most, part.maxY - y))
                autoreleasepool {
                    drawing.picture(of: piece, scale: 3, isDark: isDark)
                        .draw(in: piece.offsetBy(dx: origin.x - rect.minX, dy: origin.y - rect.minY))
                }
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
    /// The pages with their writing; the derivations of a page follow it.
    /// Without `numbers` all of them.
    func makeExport(of numbers: Set<Int>? = nil) -> DocumentExport {
        var pages: [DocumentExport.Page] = []
        let derivations = Dictionary(grouping: index.sortedDerivations, by: \.page)
        for number in layout.order where numbers?.contains(number) != false {
            let page = layout.pages[number]
            let own = derivations[number] ?? []
            let look = fullLook(of: number), ink = inkData(of: number), paper = layout.paper(of: number)
            pages.append(DocumentExport.Page(
                look: look, size: page.size, region: isBoard ? boardExport : isNotebook ? nil : paper, ink: ink,
                marks: own.map {
                    (index.number(of: $0), CGPoint(x: min($0.rect.maxX + 20, paper.maxX - 15), y: max($0.rect.midY, 15)))
                }
            ))
            for derivation in own {
                let title = L("\(self.title(of: derivation)) \(index.number(of: derivation)), page \(index.name(of: number))")
                pages.append(DocumentExport.Page(
                    look: nil, size: DocumentExport.sheet, ink: data(for: .derivation(derivation.id)),
                    formula: DocumentExport.Formula(look: look, ink: ink, rect: derivation.rect, title: title)
                ))
            }
        }
        if numbers == nil, let map, let look = pages.first?.look {
            for (box, derivation) in map.map.derivations {
                guard let ink = data(for: .derivation(derivation.id)), let rect = map.plan.rects[box.id] else { continue }
                pages.append(DocumentExport.Page(
                    look: nil, size: DocumentExport.sheet, ink: ink,
                    formula: DocumentExport.Formula(look: look, ink: inkData(of: 0), rect: rect, title: "\(box.title): \(derivation.shownTitle)")
                ))
            }
        }
        return DocumentExport(name: isNotebook ? file.name : L("\(file.name) with notes"), pages: pages)
    }

    /// Everything on a board with a little paper around it.
    private var boardExport: CGRect {
        guard let content = contentRect else {
            let sheet = DocumentExport.sheet
            return CGRect(x: (layout.size.width - sheet.width) / 2, y: (layout.size.height - sheet.height) / 2, width: sheet.width, height: sheet.height)
        }
        return content.insetBy(dx: -60, dy: -60).intersection(CGRect(origin: .zero, size: layout.size))
    }

    func export(_ numbers: Set<Int>? = nil) async throws -> URL {
        try await makeExport(of: numbers).file()
    }
}
