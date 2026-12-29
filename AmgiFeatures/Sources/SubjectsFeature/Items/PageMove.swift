//
//  PageMove.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import Theme

/// Something that went over to another page. Both pages know it, so that
/// “Undo” brings it back wherever someone is. By then other things can be on
/// both pages, so only this one goes back.
@MainActor
final class PageMove {
    static var name: String { L("Move to Another Page") }

    let from: InkKey
    let to: InkKey
    /// From the paper of the one page to that of the other.
    let way: CGAffineTransform
    /// Where it is now.
    let there: Picked

    init(from: InkKey, to: InkKey, way: CGAffineTransform, there: Picked) {
        self.from = from
        self.to = to
        self.way = way
        self.there = there
    }
}

extension DocumentModel {
    /// Puts it on another page, in one step.
    func hand(_ picked: Picked, to page: Int, by way: CGAffineTransform) {
        let own = content(of: picked), load = load(of: picked), from = key(of: picked.page), to = key(of: page)
        guard from != to, !load.isEmpty, let there = shift(load, from: picked.page, to: page, by: way) else { return }
        let move = PageMove(from: from, to: to, way: way, there: there)
        allowReturn(of: move, in: steps?(from))
        // The undo button follows to the new page.
        allowReturn(of: move, in: history?(to))
        pick(there, as: own, of: load)
    }

    /// The page before or after another one, as they are shown.
    func page(beside page: Int, by step: Int) -> Int? {
        let order = layout.order
        guard let place = order.firstIndex(of: page), order.indices.contains(place + step) else { return nil }
        return order[place + step]
    }

    /// Without a finger: there it lies as high as it was here.
    func hand(_ picked: Picked, to page: Int) {
        let place = PageItem.inside(picked.rect, of: layout.paper(of: page))
        hand(picked, to: page, by: CGAffineTransform(translationX: place.minX - picked.rect.minX, y: place.minY - picked.rect.minY))
        liveType?.wrote(on: page)
        show(page: page, rect: place)
    }

    private func allowReturn(of move: PageMove, in history: UndoManager?) {
        // The history does not keep its target, but what it runs does.
        history?.registerUndo(withTarget: move) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeBack(move) }
        }
        history?.setActionName(PageMove.name)
    }

    private func takeBack(_ move: PageMove) {
        let pages = (0..<pageCount).filter { key(of: $0) == move.from || key(of: $0) == move.to }
        guard let old = pages.first(where: { key(of: $0) == move.to }), let new = pages.first(where: { key(of: $0) == move.from }) else { return }
        // It is one step, so the other page must not do it once more.
        let managers = [steps?(move.from), steps?(move.to)].compactMap(\.self), active = managers.first { $0.isUndoing || $0.isRedoing }
        for manager in managers where manager !== active {
            // Later steps there know the page without it, so they would take
            // it away for good.
            if manager.undoActionName == PageMove.name { manager.removeAllActions(withTarget: move) } else { manager.removeAllActions() }
        }
        var now = move.there
        now.page = old
        let load = load(of: now), way = move.way.inverted()
        guard !load.isEmpty, let there = shift(load, from: old, to: new, by: way) else { return }
        allowReturn(of: PageMove(from: move.to, to: move.from, way: way, there: there), in: active)
    }

    /// - Returns: all of it on the other page.
    private func shift(_ load: ItemLoad, from old: Int, to new: Int, by way: CGAffineTransform) -> Picked? {
        guard layout.pages.indices.contains(old), layout.pages.indices.contains(new) else { return nil }
        let (from, to) = (key(of: old), key(of: new)), strokes = drawing(for: from).strokes, there = drawing(for: to).strokes, things = items(on: old)
        let ink = load.ink.sorted().filter(strokes.indices.contains).map { number -> PKStroke in
            var moved = strokes[number]
            moved.transform = moved.transform.concatenating(way)
            return moved
        }
        let left = strokes.enumerated().filter { !load.ink.contains($0.offset) }.map(\.element)
        stopChoosing()
        set(PKDrawing(strokes: left), items: things.filter { !load.items.contains($0.id) }, on: from, isStep: false)
        set(PKDrawing(strokes: there + ink), items: items(on: new) + things.filter { load.items.contains($0.id) }.map { $0.applying(way) }, on: to, isStep: false)
        return Picked(page: new, ink: InkMarks(Array(drawing(for: to).strokes.suffix(ink.count))), items: load.items, rect: .zero)
    }

    /// The same things have the frame as before, and not what lies on them.
    private func pick(_ there: Picked, as own: ItemLoad, of load: ItemLoad) {
        let first = drawing(for: key(of: there.page)).strokes.count - load.ink.count
        var new = ItemLoad()
        new.ink = Set(load.ink.sorted().enumerated().filter { own.ink.contains($0.element) }.map { first + $0.offset })
        new.items = own.items
        pick(new, on: there.page)
    }
}
