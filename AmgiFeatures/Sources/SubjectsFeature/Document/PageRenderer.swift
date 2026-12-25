//
//  PageRenderer.swift
//  SubjectsFeature
//

import PDFKit
import PencilKit
import Theme
import UIKit

/// What a page looks like without the ink on it.
struct PageLook: Hashable, Sendable {
    enum Base: Hashable, Sendable {
        /// Counted from zero.
        case pdf(URL, page: Int)
        case paper(Paper)
    }

    var base: Base
    /// In the coordinates of `PaperLayout`.
    var size: CGSize
    /// What was put on the page. The screen has its own views for that.
    var items: [PageItem] = []
    /// The same for the boxes of a map.
    var map: MindMap?
    /// What a map shows from outside: the cards, and the maps in its boxes.
    var known: [UUID: MapCards] = [:]
    var inside: [UUID: MapInside] = [:]
    /// Where the files of the items are.
    var folder: URL?
    /// Words and pieces of a slide in a colour.
    var highlights: [Highlight] = []

    var tint: PaperTint {
        if case .paper(let paper) = base { paper.tint } else { .white }
    }
}

extension PDFPage {
    /// The size a reader sees, with the page's rotation.
    var shownSize: CGSize {
        let box = bounds(for: .cropBox).size
        return rotation % 180 == 0 ? box : CGSize(width: box.height, height: box.width)
    }

    /// The other way than `paperRect`.
    func pdfRect(_ rect: CGRect) -> CGRect? {
        let box = bounds(for: .cropBox)
        guard rotation % 360 == 0, box.width > 0 else { return nil }
        let scale = box.width / PaperLayout.pageWidth
        return CGRect(
            x: box.minX + rect.minX * scale, y: box.maxY - rect.maxY * scale, width: rect.width * scale, height: rect.height * scale
        )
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

/// Draws pages from their top left corner, in the coordinates of
/// `PaperLayout`. It keeps the documents open, so it belongs to one thread.
final class PageArtist {
    private var documents: [URL: PDFDocument] = [:]

    func document(at url: URL) -> PDFDocument? {
        if let open = documents[url] { return open }
        let document = PDFDocument(url: url)
        documents[url] = document
        return document
    }

    /// `visible` leaves out lines that nobody would see.
    func draw(_ look: PageLook, in context: CGContext, visible: CGRect? = nil) {
        switch look.base {
        case .pdf(let url, let page):
            document(at: url)?.page(at: page)?.drawOnPaper(context)
            look.highlights.forEach { draw($0, in: context) }
        case .paper(let paper):
            PaperPrint(paper, size: look.size, part: visible)
                .draw(in: context, on: paper.tint, visible: visible ?? CGRect(origin: .zero, size: look.size))
        }
        if let map = look.map { MapArtist(map, known: look.known, inside: look.inside).draw(in: context, folder: look.folder, visible: visible) }
        for item in look.items where visible?.intersects(item.shownRect) != false {
            ItemArtist(item: item, folder: look.folder, paper: look.tint).draw(in: context)
        }
    }
}

private extension PageArtist {
    /// Like a real pen, the words stay as dark as they were. On a dark slide
    /// that would show nothing, so there is a little colour on top.
    func draw(_ highlight: Highlight, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        for rect in highlight.rects {
            let path = CGPath(roundedRect: rect.insetBy(dx: -3, dy: -1), cornerWidth: 3, cornerHeight: 3, transform: nil)
            for (mode, strength) in [(CGBlendMode.multiply, 0.45), (.normal, 0.08)] {
                context.setBlendMode(mode)
                context.setFillColor(highlight.tint.color.withAlphaComponent(strength).cgColor)
                context.addPath(path)
                context.fillPath()
            }
        }
    }
}

/// Makes pictures of pages away from the main thread.
actor PageRenderer {
    private let artist = PageArtist()

    /// A part of a page, `pixels` wide, with `ink` on it.
    func image(of look: PageLook, region: CGRect, pixels: CGFloat, ink: Data? = nil) -> UIImage? {
        guard !Task.isCancelled, region.width >= 1, region.height >= 1, pixels >= 1 else { return nil }
        if case .pdf(let url, let page) = look.base, artist.document(at: url)?.page(at: page) == nil { return nil }
        let scale = pixels / region.width
        let size = CGSize(width: pixels.rounded(.up), height: (region.height * scale).rounded(.up))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            look.tint.color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.scaleBy(x: scale, y: scale)
            context.cgContext.translateBy(x: -region.minX, y: -region.minY)
            artist.draw(look, in: context.cgContext, visible: region)
            guard let ink, let drawing = try? PKDrawing(data: ink) else { return }
            let written = drawing.bounds.intersection(region)
            guard !written.isNull, !written.isEmpty else { return }
            drawing.picture(of: written, scale: scale, isDark: look.tint.isDark).draw(in: written)
        }
    }

    /// All the ink of a page, without paper.
    func ink(_ key: InkKey, in folder: WritingFolder, isDark: Bool) -> (picture: UIImage, rect: CGRect)? {
        guard let data = folder.ink(key), let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        let rect = drawing.bounds.insetBy(dx: -8, dy: -8)
        guard rect.width >= 1, rect.height >= 1 else { return nil }
        return (drawing.picture(of: rect, scale: min(2000 / max(rect.width, rect.height), 1), isDark: isDark), rect)
    }

    func firstPage(of document: URL, pixels: CGFloat) -> UIImage? { page(0, of: document, pixels: pixels) }

    /// A page of a PDF, without anything written on it.
    func page(_ number: Int, of document: URL, pixels: CGFloat) -> UIImage? {
        guard let page = artist.document(at: document)?.page(at: number) else { return nil }
        let size = PaperLayout.slide(for: page.shownSize)
        return image(
            of: PageLook(base: .pdf(document, page: number), size: size), region: CGRect(origin: .zero, size: size), pixels: pixels
        )
    }

    /// The same with what is written on it.
    func page(
        _ number: Int, of document: URL, with index: WritingIndex, in folder: WritingFolder, ink: Data?, pixels: CGFloat
    ) -> UIImage? {
        guard let page = artist.document(at: document)?.page(at: number) else { return nil }
        let size = PaperLayout.slide(for: page.shownSize)
        let look = index.fullLook(of: number, size: size, document: document, folder: folder.url)
        let region = CGRect(x: 0, y: 0, width: size.width, height: size.height + (index.space[number] ?? 0))
        return image(of: look, region: region, pixels: pixels, ink: ink)
    }

    /// What is on the first page of a notebook, without the empty paper.
    func content(of file: SubjectFile, in folder: WritingFolder, pixels: CGFloat) -> UIImage? {
        let index = folder.loadIndex()
        guard let page = index.notebook?.pages.first else { return nil }
        let ink = folder.ink(index.key(of: 0))
        guard let content = index.contentRect(of: 0, ink: ink.flatMap { try? PKDrawing(data: $0) }) else { return nil }
        return image(
            of: index.fullLook(of: 0, size: page.size, document: file.url, folder: folder.url),
            region: content.insetBy(dx: -20, dy: -20), pixels: pixels, ink: ink
        )
    }

    /// The page that was open last, without opening the whole document.
    func lastPage(of file: SubjectFile, in folder: WritingFolder, pixels: CGFloat) -> UIImage? {
        let index = folder.loadIndex()
        let page = index.lastPage
        let size: CGSize
        if let notebook = index.notebook {
            guard notebook.pages.indices.contains(page) else { return nil }
            size = notebook.pages[page].size
        } else {
            guard let slide = artist.document(at: file.url)?.page(at: page) else { return nil }
            size = PaperLayout.slide(for: slide.shownSize)
        }
        let ink = folder.ink(index.key(of: page))
        var region = CGRect(x: 0, y: 0, width: size.width, height: min(size.height, NotebookPage.sheetHeight))
        if index.notebook?.isBoard == true {
            let middle = CGRect(x: size.width / 2, y: size.height / 2, width: 0, height: 0)
            let map = index.map.flatMap { MapArtist($0).plan.bounds }
            region = index.contentRect(of: page, ink: ink.flatMap { try? PKDrawing(data: $0) }, map: map) ?? middle
            region = region.insetBy(dx: min(-40, (region.width - 1000) / 2), dy: min(-40, (region.height - 500) / 2))
        }
        return image(
            of: index.fullLook(of: page, size: size, document: file.url, folder: folder.url), region: region, pixels: pixels, ink: ink
        )
    }
}

extension WritingIndex {
    func key(of page: Int) -> InkKey {
        guard let notebook, notebook.pages.indices.contains(page) else { return .page(page) }
        return .sheet(notebook.pages[page].id)
    }

    func look(of page: Int, size: CGSize, document: URL, folder: URL) -> PageLook {
        guard let notebook, notebook.pages.indices.contains(page) else {
            var look = PageLook(base: .pdf(document, page: page), size: size)
            look.highlights = highlights.filter { $0.page == page }
            return look
        }
        return notebook.pages[page].look(in: folder)
    }

    /// With everything that was put on it.
    func fullLook(of page: Int, size: CGSize, document: URL, folder: URL) -> PageLook {
        var look = look(of: page, size: size, document: document, folder: folder).with(items.filter { $0.page == page }, in: folder)
        if page == 0 { look.map = map }
        return look
    }
}

extension PageLook {
    func with(_ items: [PageItem], in folder: URL) -> PageLook {
        var full = self
        full.items = items
        full.folder = folder
        return full
    }
}

extension NotebookPage {
    /// `folder` is the one of the notebook.
    func look(in folder: URL) -> PageLook {
        guard let print else { return PageLook(base: .paper(paper), size: size) }
        return PageLook(base: .pdf(folder.appending(path: print.file), page: print.page), size: size)
    }
}
