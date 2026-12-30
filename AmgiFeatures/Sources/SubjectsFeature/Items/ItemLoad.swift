//
//  ItemLoad.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import PencilKit

/// What lies on a thing goes with it: the ink on a sticky note, or the words
/// on a picture.
struct ItemLoad: Equatable {
    /// Places in the ink of the page.
    var ink: Set<Int> = []
    var items: Set<UUID> = []

    var isEmpty: Bool { ink.isEmpty && items.isEmpty }

    init() {}

    /// This much of a line has to be on it.
    private static let share: CGFloat = 0.6

    init(on item: PageItem, strokes: [CGRect], items all: [PageItem]) {
        let paper = item.rect.insetBy(dx: -4, dy: -4)
        ink = Set(strokes.indices.filter { Self.share(of: strokes[$0], on: paper) >= Self.share })
        // Words lie on nothing, but a note or a picture carries other things.
        guard item.isPaper, let place = all.firstIndex(where: { $0.id == item.id }) else { return }
        items = Set(all[(place + 1)...].filter { Self.share(of: $0.rect, on: item.rect) >= Self.share }.map(\.id))
    }

    private static func share(of rect: CGRect, on paper: CGRect) -> CGFloat {
        // A straight line has no height.
        let rect = rect.insetBy(dx: min((rect.width - 1) / 2, 0), dy: min((rect.height - 1) / 2, 0)), part = rect.intersection(paper)
        return part.isNull ? 0 : part.width * part.height / (rect.width * rect.height)
    }
}

extension PageItem {
    /// Someone can write on it and put things there.
    var isPaper: Bool {
        switch content {
        case .note, .picture: true
        case .text, .formula: false
        }
    }

    /// From where it was to where it is now, for all that lies on it.
    func way(from old: PageItem) -> CGAffineTransform {
        var size = CGSize(width: 1, height: 1)
        switch (content, old.content) {
        // More room on a note does not make the writing larger. Larger letters
        // do.
        case (.note(let new), .note(let old)), (.text(let new), .text(let old)):
            if old.size > 0 { size = CGSize(width: new.size / old.size, height: new.size / old.size) }
        default:
            // A picture that is only wider now has everything on it wider too.
            if old.rect.width > 0 { size.width = rect.width / old.rect.width }
            size.height = old.rect.height > 0 ? rect.height / old.rect.height : size.width
        }
        return CGAffineTransform(translationX: -old.rect.minX, y: -old.rect.minY)
            .concatenating(CGAffineTransform(scaleX: size.width, y: size.height))
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
    }
}

extension DocumentModel {
    func load(on item: PageItem) -> ItemLoad {
        ItemLoad(on: item, strokes: drawing(for: key(of: item.page)).strokes.map(\.renderBounds), items: items(on: item.page))
    }

    /// Changes an item together with what lies on it, in one step.
    func change(_ item: PageItem, with load: ItemLoad) {
        guard let old = self.item(item.id), !load.isEmpty else { return change(item) }
        let new = placed(item), way = new.way(from: old), key = key(of: item.page)
        let all = items(on: item.page).map { one -> PageItem in
            if one.id == new.id { return new }
            guard load.items.contains(one.id) else { return one }
            var moved = one
            moved.rect = one.rect.applying(way)
            return moved.fitted()
        }
        guard !load.ink.isEmpty else { return setItems(all, on: key) }
        let strokes = drawing(for: key).strokes.enumerated().map { number, stroke -> PKStroke in
            guard load.ink.contains(number) else { return stroke }
            var moved = stroke
            moved.transform = stroke.transform.concatenating(way)
            return moved
        }
        set(PKDrawing(strokes: strokes), items: all, on: key)
    }

    /// An empty place near a point: nobody wants a new note on top of a box.
    /// - Parameter taken: what lies there already.
    static func free(_ rect: CGRect, among taken: [CGRect], on page: CGSize) -> CGRect {
        let paper = CGRect(origin: .zero, size: page), room: CGFloat = 12
        func isFree(_ place: CGRect) -> Bool {
            paper.contains(place) && !taken.contains { $0.insetBy(dx: -room, dy: -room).intersects(place) }
        }
        guard !isFree(rect) else { return rect }
        for ring in 1...16 {
            let away = CGFloat(ring) * 60
            // First to the right, then below, and all around.
            for step in 0..<16 {
                let angle = CGFloat(step) * .pi / 8, place = rect.offsetBy(dx: cos(angle) * away, dy: sin(angle) * away)
                if isFree(place) { return place }
            }
        }
        return rect
    }
}
