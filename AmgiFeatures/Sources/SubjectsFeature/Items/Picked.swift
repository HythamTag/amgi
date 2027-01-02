//
//  Picked.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import PencilKit
import Theme
import UIKit

/// Several things in one frame: handwriting, typed words, pictures. A finger, a
/// growing box or the lasso put them together, and then they move as one.
struct Picked: Equatable {
    var page: Int
    var ink = InkMarks()
    var items: Set<UUID> = []
    /// Around all of it, on the paper.
    var rect: CGRect
    /// The whole loop on a slide: what is printed in it belongs to it too.
    var area: CGRect?
}

/// Finds lines again on a paper that changed meanwhile. The paper can round
/// their places a little.
struct InkMarks: Equatable {
    private struct Name: Hashable {
        var time: Date
        var points: Int

        init(_ stroke: PKStroke) {
            time = stroke.path.creationDate
            points = stroke.path.count
        }
    }

    /// Two pieces of one line have the same name.
    private var places: [Name: [CGRect]] = [:]
    private(set) var count = 0
    private static let near: CGFloat = 1.5

    init(_ strokes: [PKStroke] = []) {
        for stroke in strokes { places[Name(stroke), default: []].append(stroke.renderBounds) }
        count = strokes.count
    }

    var isEmpty: Bool { count == 0 }

    func contains(_ stroke: PKStroke) -> Bool {
        guard !isEmpty, let found = places[Name(stroke)] else { return false }
        let rect = stroke.renderBounds
        return found.contains {
            abs($0.minX - rect.minX) < Self.near && abs($0.minY - rect.minY) < Self.near && abs($0.maxX - rect.maxX) < Self.near
                && abs($0.maxY - rect.maxY) < Self.near
        }
    }
}

/// What a growing box or a loop has in it. It looks at every line only once,
/// so it can follow a finger.
@MainActor
final class AreaFinder {
    private let strokes: [PKStroke]
    private let rects: [CGRect]
    private let items: [PageItem]
    private var points: [Int: [CGPoint]] = [:]

    /// This much of a line has to be in a loop.
    private static let share = 0.6

    init(strokes: [PKStroke], items: [PageItem]) {
        self.strokes = strokes
        rects = strokes.map(\.renderBounds)
        self.items = items
    }

    /// The drag box and the freehand lasso use the same containment rule.
    func load(in area: CGRect) -> ItemLoad {
        load(around: area, contains: area.contains)
    }

    func load(in loop: CGPath) -> ItemLoad {
        load(around: loop.boundingBoxOfPath, contains: { loop.contains($0) })
    }

    private func load(around area: CGRect, contains: (CGPoint) -> Bool) -> ItemLoad {
        var load = ItemLoad()
        load.ink = Set(rects.indices.filter { number in
            guard area.intersects(rects[number]) else { return false }
            let samples = points(of: number)
            return !samples.isEmpty && Double(samples.count(where: contains)) >= Double(samples.count) * Self.share
        })
        load.items = Set(items.filter { contains(CGPoint(x: $0.rect.midX, y: $0.rect.midY)) }.map(\.id))
        return load
    }

    /// Where these lines are, for a sign that they are in it.
    func rects(of load: ItemLoad) -> [CGRect] { load.ink.map { rects[$0] } + items.filter { load.items.contains($0.id) }.map(\.shownRect) }

    private func points(of number: Int) -> [CGPoint] {
        if let known = points[number] { return known }
        let sampled = strokes[number].visibleInk(step: 6).flatMap(\.points)
        points[number] = sampled
        return sampled
    }
}

extension PageItem {
    /// Moved, or larger and smaller with its letters, as a part of something.
    func applying(_ way: CGAffineTransform) -> PageItem {
        var new = self
        new.rect = rect.applying(way)
        // Only wider or only higher, letters stay as they are.
        if way.a != 1, abs(way.a - way.d) < 0.001, let text {
            new.text?.size = min(max(text.size * way.a, Self.letters.lowerBound), Self.letters.upperBound)
        }
        return new.fitted()
    }
}

extension DocumentModel {
    // MARK: What is in it

    /// Nothing has a frame any more.
    func stopChoosing() {
        if chosenItem != nil { chosenItem = nil }
        if picked != nil { picked = nil }
    }

    /// One thing alone keeps its own frame, with everything it can do.
    func pick(_ load: ItemLoad, on page: Int) {
        if load.ink.isEmpty, load.items.count == 1 {
            chosenItem = load.items.first
            addsMore = true
            return
        }
        chosenItem = nil
        picked = load.isEmpty ? nil : frame(around: load, on: page)
    }

    /// Someone taps one more thing, or one that is in the frame already.
    func pickAlso(_ load: ItemLoad, on page: Int) {
        var all = picked.map(content) ?? ItemLoad()
        if let chosenItem, picked == nil { all.items = [chosenItem] }
        if load.ink.isSubset(of: all.ink), load.items.isSubset(of: all.items) {
            all.ink.subtract(load.ink)
            all.items.subtract(load.items)
        } else {
            all.ink.formUnion(load.ink)
            all.items.formUnion(load.items)
        }
        pick(all, on: page)
    }

    func hasSomething(on page: Int) -> Bool { !drawing(for: key(of: page)).strokes.isEmpty || !items(on: page).isEmpty }

    /// Everything on one page, or every box of a map.
    func pickEverything(on page: Int) {
        if let map, !map.plan.rects.isEmpty { return map.choose(Set(map.plan.rects.keys)) }
        var load = ItemLoad()
        load.ink = Set(drawing(for: key(of: page)).strokes.indices)
        load.items = Set(items(on: page).map(\.id))
        pick(load, on: page)
    }

    /// Whether that is everything in the frame.
    func isAllPicked(_ load: ItemLoad) -> Bool {
        guard let picked else { return load.ink.isEmpty && load.items == chosenItem.map { [$0] } }
        let all = content(of: picked)
        return all.ink == load.ink && all.items == load.items
    }

    private func frame(around load: ItemLoad, on page: Int) -> Picked {
        let strokes = drawing(for: key(of: page)).strokes, own = load.ink.sorted().filter(strokes.indices.contains).map { strokes[$0] }
        let rects = own.map(\.renderBounds) + items(on: page).filter { load.items.contains($0.id) }.map(\.shownRect)
        let around = rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) }.insetBy(dx: -Self.room, dy: -Self.room)
        // No frame stands out of the page.
        let inside = layout.pages.indices.contains(page) ? around.intersection(layout.paper(of: page)) : around
        return Picked(page: page, ink: InkMarks(own), items: load.items, rect: inside.isNull ? around : inside)
    }

    /// Between the writing and its frame.
    private static let room: CGFloat = 6

    func content(of picked: Picked) -> ItemLoad {
        var load = ItemLoad()
        if !picked.ink.isEmpty {
            let strokes = drawing(for: key(of: picked.page)).strokes
            load.ink = Set(strokes.indices.filter { picked.ink.contains(strokes[$0]) })
        }
        load.items = picked.items
        return load
    }

    /// With what lies on a note or a picture.
    func load(of picked: Picked) -> ItemLoad {
        var load = content(of: picked)
        for item in items(on: picked.page) where picked.items.contains(item.id) && item.isPaper {
            let more = self.load(on: item)
            load.ink.formUnion(more.ink)
            load.items.formUnion(more.items)
        }
        return load
    }

    func strokes(of picked: Picked) -> [PKStroke] {
        drawing(for: key(of: picked.page)).strokes.filter(picked.ink.contains)
    }

    /// After “Undo”, or when its ink became type: a frame around nothing helps
    /// nobody.
    func checkPicked() {
        guard let picked else { return }
        let load = content(of: picked), there = Set(items(on: picked.page).map(\.id))
        if load.ink.count != picked.ink.count || !picked.items.isSubset(of: there) { self.picked = nil }
    }

    /// The writing below a finger: a whole word or a whole formula, with the
    /// colour behind it.
    /// - Parameter reach: how far beside a line, on the paper.
    func writing(at point: CGPoint, on page: Int, reach: CGFloat) -> Set<Int> {
        let strokes = drawing(for: key(of: page)).strokes, rects = strokes.map(\.renderBounds)
        let band = CGRect(x: point.x - 1200, y: point.y - 260, width: 2400, height: 520)
        guard rects.contains(where: { $0.insetBy(dx: -reach, dy: -reach).contains(point) }) else { return [] }
        var ink: [InkStroke] = [], owner: [Int] = []
        let near = strokes.indices.filter { rects[$0].intersects(band) }
        for number in near {
            for one in InkStroke.strokes(of: strokes[number]) {
                ink.append(one)
                owner.append(number)
            }
        }
        let markers = near.filter { strokes[$0].ink.inkType == .marker }
        let hit = InkPick.piece(at: point, in: ink, reach: reach)
        let found = Set(hit.indices.map { owner[$0] })
        if hit.isFrame { return found }
        guard !found.isEmpty else { return Set(markers.last { rects[$0].contains(point) }.map { [$0] } ?? []) }
        let area = found.map { rects[$0] }.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -6, dy: -6)
        return found.union(markers.filter { area.contains(CGPoint(x: rects[$0].midX, y: rects[$0].midY)) })
    }

    /// A line of a highlighter alone, over words that are printed there.
    func isOnlyMarker(_ ink: Set<Int>, on page: Int) -> Bool {
        let strokes = drawing(for: key(of: page)).strokes
        return ink.allSatisfy { strokes.indices.contains($0) && strokes[$0].ink.inkType == .marker }
    }

    // MARK: Changes

    /// Moves it or changes its size, in one step for “Undo”.
    func move(_ picked: Picked, by way: CGAffineTransform) {
        let own = content(of: picked), load = load(of: picked), key = key(of: picked.page)
        guard !load.isEmpty, !way.isIdentity else { return }
        let strokes = drawing(for: key).strokes.enumerated().map { number, stroke -> PKStroke in
            guard load.ink.contains(number) else { return stroke }
            var moved = stroke
            moved.transform = stroke.transform.concatenating(way)
            return moved
        }
        let items = items(on: picked.page).map { load.items.contains($0.id) ? $0.applying(way) : $0 }
        self.picked = nil
        set(PKDrawing(strokes: strokes), items: items, on: key)
        // The places in the ink stay the same, also when a board has grown.
        self.picked = frame(around: own, on: picked.page)
    }

    func colour(_ picked: Picked, _ colour: PenColour, words tint: String) {
        let own = content(of: picked), key = key(of: picked.page)
        let strokes = drawing(for: key).strokes.enumerated().map { number, stroke -> PKStroke in
            guard own.ink.contains(number), stroke.ink.inkType != .marker else { return stroke }
            return PKStroke(ink: PKInk(stroke.ink.inkType, color: UIColor(amgiHex: colour.hex) ?? .black), path: stroke.path, transform: stroke.transform, mask: stroke.mask)
        }
        let items = items(on: picked.page).map { item -> PageItem in
            guard own.items.contains(item.id), case .text = item.content else { return item }
            var new = item
            new.colour = tint
            return new
        }
        set(PKDrawing(strokes: strokes), items: items, on: key)
    }

    /// The chosen writing with each line straightened and its letters put on
    /// the writing guide.
    private func alignedStrokes(for picked: Picked) -> [PKStroke]? {
        let key = key(of: picked.page), own = content(of: picked), strokes = drawing(for: key).strokes
        let paper = layout.paper(of: picked.page)
        let plans = WritingGuide.alignments(in: strokes, indices: Array(own.ink).sorted())
            .filter { WritingGuide.shouldApply($0) && WritingGuide.fits($0, in: strokes, paper: paper) }
        guard !plans.isEmpty else { return nil }
        let new = plans.reduce(strokes) { WritingGuide.applying($1, to: $0) }
        return PKDrawing(strokes: new) == PKDrawing(strokes: strokes) ? nil : new
    }

    func canAlignLetters(_ picked: Picked) -> Bool { alignedStrokes(for: picked) != nil }

    /// Straightens every chosen line, snaps it to the nearest guide and lines
    /// up the letters on its baseline. One step for “Undo”.
    func alignLetters(_ picked: Picked) {
        guard let new = alignedStrokes(for: picked) else { return }
        let key = key(of: picked.page), own = content(of: picked)
        self.picked = nil
        set(PKDrawing(strokes: new), items: items(on: picked.page), on: key)
        self.picked = frame(around: own, on: picked.page)
    }

    /// Whether some chosen pen line has a shape that smoothing can touch.
    func canFixLetterShapes(_ picked: Picked) -> Bool { fixedStrokes(for: picked) != nil }

    private func fixedStrokes(for picked: Picked) -> [PKStroke]? {
        let key = key(of: picked.page), own = content(of: picked), strokes = drawing(for: key).strokes
        guard !own.ink.isEmpty else { return nil }
        var new = strokes
        for number in own.ink where strokes.indices.contains(number) {
            new[number] = WritingSmoother.corrected(strokes[number])
        }
        return PKDrawing(strokes: new) == PKDrawing(strokes: strokes) ? nil : new
    }

    /// Calms the shape of each chosen pen line while keeping its corners and
    /// ends. One step for “Undo”.
    func fixLetterShapes(_ picked: Picked) {
        guard let new = fixedStrokes(for: picked) else { return }
        let key = key(of: picked.page), own = content(of: picked)
        self.picked = nil
        set(PKDrawing(strokes: new), items: items(on: picked.page), on: key)
        self.picked = frame(around: own, on: picked.page)
    }

    func canClean(_ picked: Picked) -> Bool { !cleanLines(in: picked).isEmpty }

    /// Straight lines, circles and shapes with corners instead of the lines in
    /// the frame that nearly are one.
    func clean(_ picked: Picked) {
        let own = content(of: picked), key = key(of: picked.page), new = cleanLines(in: picked)
        guard !new.isEmpty else { return }
        let strokes = drawing(for: key).strokes.enumerated().map { new[$0.offset] ?? $0.element }
        self.picked = nil
        set(PKDrawing(strokes: strokes), items: items(on: picked.page), on: key)
        self.picked = frame(around: own, on: picked.page)
    }

    private func cleanLines(in picked: Picked) -> [Int: PKStroke] {
        let own = content(of: picked).ink, strokes = drawing(for: key(of: picked.page)).strokes
        // Whoever chose a whole text wants something else, and looking takes
        // time.
        guard !own.isEmpty, own.count <= 40 else { return [:] }
        var found: [Int: PKStroke] = [:]
        for number in own where strokes.indices.contains(number) {
            let old = strokes[number], points = old.path.map(\.location), size = hypot(old.transform.a, old.transform.b)
            guard let shape = CleanShape(points, scale: max(size, 0.01)), old.ink.inkType != .marker || shape.isStraight else { continue }
            var new = shape.stroke(like: old)
            new.transform = old.transform
            // It is clean already.
            if new.path.count == points.count, zip(new.path, points).allSatisfy({ hypot($0.location.x - $1.x, $0.location.y - $1.y) < 1 }) { continue }
            found[number] = new
        }
        return found
    }

    func delete(_ picked: Picked) {
        let load = load(of: picked), key = key(of: picked.page)
        self.picked = nil
        let left = drawing(for: key).strokes.enumerated().filter { !load.ink.contains($0.offset) }.map(\.element)
        set(PKDrawing(strokes: left), items: items(on: picked.page).filter { !load.items.contains($0.id) }, on: key)
    }

    func duplicate(_ picked: Picked) {
        let load = load(of: picked), page = layout.paper(of: picked.page)
        let place = PageItem.inside(picked.rect.offsetBy(dx: 24, dy: 24), of: page)
        let way = CGAffineTransform(translationX: place.minX - picked.rect.minX, y: place.minY - picked.rect.minY)
        let strokes = drawing(for: key(of: picked.page)).strokes
        put(
            PKDrawing(strokes: load.ink.sorted().map { strokes[$0] }).transformed(using: way),
            items(on: picked.page).filter { load.items.contains($0.id) }.map { $0.applying(way) }, on: picked.page
        )
    }

    /// Copies of ink and things that are somewhere already.
    func put(_ ink: PKDrawing, _ things: [PageItem], on page: Int) {
        let key = key(of: page), old = drawing(for: key).strokes, new = ink.strokes
        // The writing of typed words comes back once, not twice.
        let copies = things.map { PageItem(page: page, rect: $0.rect, content: $0.content, colour: $0.colour) }
        stopChoosing()
        set(PKDrawing(strokes: old + new), items: items(on: page) + copies, on: key)
        var load = ItemLoad()
        load.ink = Set(old.count..<old.count + new.count)
        load.items = Set(copies.map(\.id))
        pick(load, on: page)
    }
}
