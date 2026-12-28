//
//  RubbingOut.swift
//  SubjectsFeature
//

import CoreGraphics
import Handwriting
import PencilKit
import UIKit

extension Rubber {
    /// The words that it touched.
    @MainActor
    func words(of text: TypedText, shownAs shown: NSAttributedString, at corner: CGPoint, width: CGFloat) -> Set<TypedText.Word> {
        guard bounds.maxX > corner.x, bounds.minX < corner.x + width, bounds.maxY > corner.y else { return [] }
        return text.words(shownAs: shown, at: corner, width: width, where: touches)
    }

    /// What is left of typed words, or `nil` when it touched none.
    @MainActor
    func left(of text: TypedText, at corner: CGPoint, width: CGFloat) -> TypedText? {
        let gone = words(of: text, shownAs: text.attributed(TypedLook(width: width)), at: corner, width: width)
        return gone.isEmpty ? nil : text.without(gone)
    }

    /// The same for a way with long sides.
    func crosses(_ way: [CGPoint]) -> Bool {
        zip(way, way.dropFirst()).contains { from, to in
            let steps = max(Int((hypot(to.x - from.x, to.y - from.y) / max(radius * 0.5, 0.5)).rounded(.up)), 1)
            return touches((0...steps).map { step in
                let part = CGFloat(step) / CGFloat(steps)
                return CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
            })
        }
    }

    /// As narrow as a finger tip on the screen: whoever rubs out a line means
    /// nothing in the next one.
    func narrow(at scale: CGFloat) -> Rubber { Rubber(points, radius: min(radius, 8 / max(scale, 0.01))) }
}

extension DocumentModel {
    /// The eraser went over a page. PencilKit takes away the ink, and this all
    /// that is type: words, formulas, and what a map says.
    /// - Parameter tookInk: then someone meant the ink, and not the paper
    ///   below it.
    func rubOut(_ rubber: Rubber, on page: Int, tookInk: Bool) {
        guard mode == .write, page < pageCount else { return }
        let old = items(on: page), new = old.compactMap { left(of: $0, rubber) }
        var isDone = tookInk
        if new != old {
            setItems(new, on: key(of: page))
            isDone = true
        }
        if map?.pen.rubOut(rubber, isDone: isDone) == true { isDone = true }
        // Paper without a word on it is all that is left to mean.
        guard !isDone, let empty = old.last(where: { $0.isEmptyNote && rubber.touches($0.rect) }), load(on: empty).isEmpty else { return }
        delete(empty)
    }

    private func left(of item: PageItem, _ rubber: Rubber) -> PageItem? {
        guard rubber.bounds.intersects(item.rect) else { return item }
        switch item.content {
        case .text(let text), .note(let text):
            let corner = CGPoint(x: item.rect.minX + PageItem.padding, y: item.rect.minY + PageItem.padding)
            guard let left = rubber.left(of: text, at: corner, width: item.wordsWidth) else { return item }
            return item.with(left, before: text)
        case .formula: return rubber.touches(item.rect.insetBy(dx: 3, dy: 3)) ? nil : item
        // People draw on pictures, and rub out what they drew.
        case .picture: return item
        }
    }
}

extension PageItem {
    /// `nil` when nothing is left. A sticky note is paper, and stays without
    /// words.
    func with(_ left: TypedText, before text: TypedText) -> PageItem? {
        if case .text = content, left.isEmpty { return nil }
        var new = self
        new.text = left.lines.isEmpty ? TypedText(lines: [.init()], font: text.font, size: text.size) : left
        return new.fitted()
    }

    fileprivate var isEmptyNote: Bool { if case .note(let text) = content { text.isEmpty } else { false } }
}
