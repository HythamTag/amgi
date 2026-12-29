//
//  CrossingOut.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import UIKit

extension TypedText {
    /// The words at certain places.
    /// - Parameter shown: the words as they are drawn from `corner` on.
    @MainActor
    func words(shownAs shown: NSAttributedString, at corner: CGPoint, width: CGFloat, where isMeant: (CGRect) -> Bool) -> Set<Word> {
        let words = allWords
        guard !words.isEmpty else { return [] }
        let storage = NSTextStorage(attributedString: shown), manager = NSLayoutManager()
        let area = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        area.lineFragmentPadding = 0
        manager.addTextContainer(area)
        storage.addLayoutManager(manager)
        return Set(words.filter { word in
            let range = NSRange(location: offset(of: .init(line: word.line, offset: word.letters.lowerBound)), length: word.letters.count)
            let rect = manager.boundingRect(forGlyphRange: unsafe manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: area)
            // A line is taller than its letters.
            return isMeant(rect.insetBy(dx: 0, dy: rect.height * 0.22).offsetBy(dx: corner.x, dy: corner.y))
        })
    }
}

extension Scribble {
    /// How much of a thing has to lie below it.
    static let enough: CGFloat = 0.6

    /// The words below it.
    @MainActor
    func words(of text: TypedText, shownAs shown: NSAttributedString, at corner: CGPoint, width: CGFloat) -> Set<TypedText.Word> {
        guard bounds.maxX > corner.x, bounds.minX < corner.x + width, bounds.maxY > corner.y else { return [] }
        return text.words(shownAs: shown, at: corner, width: width) { share(of: $0) >= Self.enough }
    }

    /// What is left of typed words, or `nil` when all of them stay.
    @MainActor
    func left(of text: TypedText, at corner: CGPoint, width: CGFloat) -> TypedText? {
        let gone = words(of: text, shownAs: text.attributed(TypedLook(width: width)), at: corner, width: width)
        return gone.isEmpty ? nil : text.without(gone)
    }
}

extension DocumentModel {
    /// Someone crossed out writing, or else typed words and formulas. All of it
    /// is one step. Returns whether there was something.
    func crossOut(_ line: PKStroke, _ scribble: Scribble, _ gone: [PKStroke], on key: InkKey) -> Bool {
        guard scribble.isStrong, let page = (0..<pageCount).first(where: { self.key(of: $0) == key }) else { return false }
        let old = items(on: page), new = gone.isEmpty ? old.compactMap { left(of: $0, scribble) } : old
        guard !gone.isEmpty || new != old else { return false }
        let all = gone + [line], marks = Set(all.map(\.mark))
        set(PKDrawing(strokes: drawing(for: key).strokes.filter { !marks.contains($0.mark) }), items: new, on: key, without: line.mark)
        skipScribble(on: key)
        melt?(key, PKDrawing(strokes: all))
        return true
    }

    /// "Undo" after a scribble takes back the scribble too.
    func skipScribble(on key: InkKey) {
        (history?(key) as? PenHistory)?.skipScribble { [weak self] in
            let index = self?.index
            return { self?.index == index }
        }
    }

    /// Where the typed words and formulas are that would go.
    func below(_ scribble: Scribble, on page: Int) -> [CGRect] {
        guard scribble.isStrong else { return [] }
        return items(on: page).compactMap { item in
            guard item.shownRect.intersects(scribble.bounds) else { return nil }
            let new = left(of: item, scribble)
            return new == nil ? item.shownRect : new == item ? nil : item.rect.intersection(scribble.bounds)
        }
    }

    private func left(of item: PageItem, _ scribble: Scribble) -> PageItem? {
        switch item.content {
        case .text(let text), .note(let text):
            let padding = PageItem.padding
            let corner = CGPoint(x: item.rect.minX + padding, y: item.rect.minY + padding)
            guard let left = scribble.left(of: text, at: corner, width: item.wordsWidth) else { return item }
            return item.with(left, before: text)
        case .formula: return scribble.share(of: item.rect) >= Scribble.enough ? nil : item
        // People draw on pictures.
        case .picture: return item
        }
    }
}
