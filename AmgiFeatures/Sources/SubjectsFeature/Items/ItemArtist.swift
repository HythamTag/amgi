//
//  ItemArtist.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Theme
import UIKit

/// Draws one item in the coordinates of `PaperLayout`: the same on the screen,
/// in a picture and in a PDF. Needs a current UIKit context.
struct ItemArtist {
    let item: PageItem
    let folder: URL?
    let paper: PaperTint

    private static let corner: CGFloat = 6

    func draw(in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        switch item.content {
        case .text(let text): draw(text, in: context)
        case .note(let text):
            fill(item.noteTint ?? .yellowNote, corner: 3, in: context)
            draw(text, in: context)
        case .formula(_, let file):
            // The formula itself is black.
            if paper.isDark { fill(.white, corner: Self.corner, in: context) }
            drawFormula(file, in: context)
        case .picture(let file, let source):
            drawPicture(file)
            if let source { draw(source) }
        }
    }

    private func fill(_ tint: PaperTint, corner: CGFloat, in context: CGContext) {
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 1), blur: 4, color: UIColor.black.withAlphaComponent(0.22).cgColor)
        tint.color.setFill()
        UIBezierPath(roundedRect: item.rect, cornerRadius: corner).fill()
        context.restoreGState()
    }

    private func draw(_ text: TypedText, in context: CGContext) {
        // Sharp on a page that is zoomed in, and in print.
        let pixels: CGFloat = abs(context.ctm.a) > 4 ? 8 : 4
        text.attributed(TypedLook(colour: item.wordColour(on: paper), width: item.wordsWidth, folder: folder, pixels: pixels)).draw(
            with: item.rect.insetBy(dx: PageItem.padding, dy: PageItem.padding),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        )
    }

    /// Letters stay letters in a new PDF.
    private func drawFormula(_ file: String, in context: CGContext) {
        guard let url = folder?.appending(path: file), let page = CGPDFDocument(url as CFURL)?.page(at: 1) else { return drawMissing() }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return }
        context.translateBy(x: item.rect.minX, y: item.rect.maxY)
        context.scaleBy(x: item.rect.width / box.width, y: -item.rect.height / box.height)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
    }

    private func drawPicture(_ file: String) {
        guard let url = folder?.appending(path: file), let picture = ItemPictures.shared.picture(at: url) else { return drawMissing() }
        picture.draw(in: item.rect)
    }

    /// Where the piece is from.
    private func draw(_ source: PageItem.Source) {
        L("\(source.name), page \(source.page + 1)").draw(
            with: CGRect(x: item.rect.minX, y: item.rect.maxY + 4, width: item.rect.width, height: PageItem.captionHeight - 4),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: UIFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: paper.color(of: WordTint.blue)], context: nil
        )
    }

    /// The file is gone. The frame shows that something was here.
    private func drawMissing() {
        paper.color(of: PaperInk.strong).setStroke()
        let frame = UIBezierPath(roundedRect: item.rect.insetBy(dx: 1, dy: 1), cornerRadius: Self.corner)
        frame.lineWidth = 2
        frame.stroke()
    }
}

/// Pictures on the pages. A page is drawn many times, a file is read once.
final class ItemPictures: Sendable {
    static let shared = ItemPictures()

    /// Safe to use from every thread.
    private nonisolated(unsafe) let pictures = NSCache<NSURL, UIImage>()

    private init() { pictures.totalCostLimit = 60_000_000 }

    func picture(at url: URL) -> UIImage? {
        if let picture = pictures.object(forKey: url as NSURL) { return picture }
        guard let data = try? Data(contentsOf: url), let picture = UIImage(data: data) else { return nil }
        pictures.setObject(picture, forKey: url as NSURL, cost: Int(picture.size.width * picture.size.height) * 4)
        return picture
    }
}
