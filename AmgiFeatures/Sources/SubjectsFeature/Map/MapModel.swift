//
//  MapModel.swift
//  SubjectsFeature
//

import AppCore
import Foundation
import Handwriting
import Observation
import PencilKit
import Theme
import UIKit

/// The map on an open page: its boxes on the paper, and what someone does with
/// them. What is written on the paper is still the page's.
@Observable @MainActor
final class MapModel {
    /// Someone types the name of a box.
    struct Naming: Equatable {
        var box: UUID
        /// It goes away again when it gets no name.
        var isNew: Bool
    }

    /// What “Undo” brings back.
    private struct State {
        var map: MindMap
        var page: NotebookPage
        var items: [PageItem]
        var covers: [Cover]
        var ink: PKDrawing
    }

    private(set) var artist: MapArtist
    var chosen: Set<UUID> = [] {
        didSet { if chosen != oldValue { withdrawOffer() } }
    }
    /// The menu was beside these boxes, so another tap means the name.
    @ObservationIgnored private(set) var isOffered = false
    /// Shows the menu beside the chosen boxes.
    @ObservationIgnored var onMenu: (() -> Void)?
    @ObservationIgnored private var offering: Task<Void, Never>?
    /// Whether a round of cards can start from here.
    @ObservationIgnored var canStudy = false
    /// What a box asks for outside of the map.
    var wish: MapBoxWish?
    /// Only to look at, such as beside a card.
    var isFixed = false
    /// Someone only reads: a tap opens things, and nothing moves.
    var isRead = false
    private(set) var style = MapStyle.map
    /// The next loop chooses boxes, and asks nothing about what is in it.
    var picksBoxes = false
    /// Something is asked or tested. Then the bar for it takes the place of the
    /// pens: there is never more than one.
    var hasBar: Bool { test != nil }
    /// Every tap adds a box to the chosen ones, or takes it away.
    var isChoosing = false
    /// The next tap on a box draws a line to it from here.
    var connecting: UUID? { didSet { if connecting == nil { goesUnder = false } } }
    /// Or puts the box and its branch under the one that is tapped.
    private(set) var goesUnder = false
    private(set) var naming: Naming?
    /// What was just done, with the way back.
    var note: String?
    /// The line whose words are being changed.
    var line: UUID?
    /// The box that is open, with everything in it.
    var opened: UUID?
    /// It opens with a new line of words, ready to type in.
    @ObservationIgnored var opensForWords = false
    /// The line that crosses something out right now.
    @ObservationIgnored var scribble: PKStroke.Mark?
    /// All others are pale.
    private(set) var focus: UUID?
    /// The boxes with the words that someone looks for.
    var found: Set<UUID>?
    /// The maps in its boxes, once they have been read.
    private(set) var inside: [UUID: MapInside] = [:]
    /// Boxes that become cards.
    var cardsWish: MapCardsSheet.Wish?
    /// The box that gets a map in it.
    var fills: UUID?
    /// How well someone knows the cards of each box.
    private(set) var known: [UUID: MapCards] = [:]
    /// Someone draws it again from memory.
    var memory: MemoryMap?
    /// In a test: what is still covered.
    private(set) var test: MapTest?

    /// Boxes and lines that someone draws.
    @ObservationIgnored private(set) lazy var pen = MapPenModel(map: self, model: model)

    @ObservationIgnored private var beforeNaming: State?
    /// It owns this map. Closed, there is nothing left to change.
    @ObservationIgnored private(set) weak var model: DocumentModel?

    init?(model: DocumentModel) {
        guard let map = model.index.map else { return nil }
        self.model = model
        artist = MapArtist(map, ink: MapInk(on: model.look(of: 0).tint))
    }

    /// Something can have come onto the map while it was closed, and then the
    /// paper is too small.
    func fit() {
        guard let old = model?.index.notebook?.pages.first else { return }
        var page = old
        guard page.grow(around: plan.bounds) != .zero || page != old else { return }
        apply(isForced: true) { _ in }
    }

    var map: MindMap { artist.map }
    var plan: MapPlan { artist.plan }

    /// The only chosen one.
    var one: MapBox? { chosen.count == 1 ? map[chosen.first] : nil }

    /// Around everything that is chosen.
    var chosenArea: CGRect? {
        let rects = chosen.compactMap { plan.rects[$0] }
        return rects.first.map { rects.dropFirst().reduce($0) { $0.union($1) } }
    }

    /// Whether one of them has a colour of its own.
    var canFollow: Bool { chosen.contains { map[$0]?.colourName != nil && map[$0]?.parent != map.middle.id } }

    /// What is not pale, or `nil` when nothing is.
    var bright: Set<UUID>? { found ?? focus.map { Set(map.branch(of: $0).map(\.id)) } }

    // MARK: Changes

    private var state: State? {
        guard let model, let page = model.index.notebook?.pages.first else { return nil }
        return State(map: map, page: page, items: model.index.items, covers: model.index.covers, ink: model.drawing(for: model.key(of: 0)))
    }

    /// All changes go through here: the boxes find their places again, the
    /// writing beside them comes along, and one “Undo” takes back everything.
    func change(_ change: (inout MindMap) -> Void) {
        endNaming()
        guard let before = state, apply(change) else { return }
        allowUndo(to: before)
    }

    /// Something that was written becomes a part of the map.
    /// - Parameter isStep: `false` for what follows from the step before.
    func change(ink: (([PKStroke]) -> [PKStroke])?, isStep: Bool = true, _ change: (inout MindMap) -> Void) {
        endNaming()
        guard let before = state, apply(ink: ink, change), isStep else { return }
        LastSteps.note("map changed: \(before.map.boxes.count) → \(map.boxes.count) boxes, \(before.ink.strokes.count) → \(self.ink.count) lines of the pen")
        allowUndo(to: before)
    }

    /// What was written on the paper of the map.
    var ink: [PKStroke] { model.map { $0.drawing(for: $0.key(of: 0)).strokes } ?? [] }

    /// Sticky notes and pictures: people write on them.
    var papers: [CGRect] { model?.items(on: 0).filter(\.isPaper).map(\.rect) ?? [] }

    /// Writing that becomes type in the boxes, and what someone drew that
    /// becomes a box or a line.
    func turn(_ strokes: [PKStroke], isStep: Bool = true, left: @escaping ([PKStroke]) -> [PKStroke], _ change: (inout MindMap) -> Void) {
        let before = added
        self.change(ink: left, isStep: isStep, change)
        let now = added, move = CGAffineTransform(translationX: now.width - before.width, y: now.height - before.height)
        guard let model else { return }
        model.melt?(model.key(of: 0), PKDrawing(strokes: strokes).transformed(using: move))
    }

    /// How far the paper grew to the left and up, and everything on it moved.
    private var added: CGSize { model?.index.notebook?.pages.first?.added ?? .zero }

    /// Returns whether there was something to change.
    @discardableResult
    private func apply(
        isForced: Bool = false, ink: (([PKStroke]) -> [PKStroke])? = nil, _ change: (inout MindMap) -> Void
    ) -> Bool {
        guard let old = state else { return false }
        var new = old
        change(&new.map)
        new.map.dress()
        if let ink { new.ink = PKDrawing(strokes: ink(old.ink.strokes)) }
        guard isForced || new.map != old.map || ink != nil else { return false }
        var plan = MapArtist(new.map, ink: artist.ink, known: known, inside: inside, old: artist.boxes).plan
        if keepCorners(of: &new.map, plan) { plan = MapArtist(new.map, ink: artist.ink, known: known, inside: inside, old: artist.boxes).plan }
        if makeWay(on: &new.map, plan) { plan = MapArtist(new.map, ink: artist.ink, known: known, inside: inside, old: artist.boxes).plan }
        // There is always empty paper around the map.
        let shift = new.page.grow(around: plan.bounds)
        if shift != .zero {
            new.map.center = new.map.center.moved(shift)
            crowded = crowded.mapValues { $0.offsetBy(dx: shift.width, dy: shift.height) }
            plan = MapArtist(new.map, ink: artist.ink, known: known, inside: inside, old: artist.boxes).plan
        }
        follow(from: self.plan, to: plan, shift, &new)
        set(new)
        return true
    }

    /// Someone changes its size and its place at once.
    @ObservationIgnored private var placed: UUID?

    /// By hand a box that gets larger grows to the right and down.
    private func keepCorners(of new: inout MindMap, _ plan: MapPlan) -> Bool {
        guard !new.isTidy, !map.isTidy else { return false }
        var hasMoved = false
        for (id, rect) in plan.rects {
            guard id != placed, let before = self.plan.rects[id], before.size != rect.size, let place = new[id]?.place, place == map[id]?.place else { continue }
            new.change(id) {
                $0.place = place.moved(CGSize(width: (rect.width - before.width) / 2, height: (rect.height - before.height) / 2))
            }
            hasMoved = true
        }
        return hasMoved
    }

    /// Boxes that became larger under the pen, and how they were before. The
    /// others make way when it rests, because a map that moves while someone
    /// writes is in the way.
    @ObservationIgnored private var crowded: [UUID: CGRect] = [:]
    @ObservationIgnored private var isUnderPen = false
    var isCrowded: Bool { !crowded.isEmpty }

    /// What is written needs more room than its box has.
    func grow(_ id: UUID, _ change: (inout MindMap) -> Void) {
        if crowded[id] == nil { crowded[id] = plan.rects[id] }
        isUnderPen = true
        defer { isUnderPen = false }
        self.change(ink: nil, isStep: false, change)
    }

    /// The pen rests.
    func makeWay() {
        guard isCrowded else { return }
        apply(isForced: true) { _ in }
    }

    /// By hand no box lies over another one only because it became larger.
    private func makeWay(on new: inout MindMap, _ plan: MapPlan) -> Bool {
        guard !isUnderPen else { return false }
        let old = self.plan.rects.merging(crowded) { $1 }
        crowded = [:]
        guard !new.isTidy, !map.isTidy else { return false }
        let moves = MapRoom(from: old, to: plan.rects, middle: new.middle.id).moves
        guard !moves.isEmpty else { return false }
        new.keepPlaces(plan)
        new.shift(moves, plan)
        return true
    }

    private func set(_ new: State) {
        guard let model else { return }
        draw(new.map)
        let old = added, now = new.page.added ?? .zero
        let move = CGSize(width: now.width - old.width, height: now.height - old.height)
        model.changePages { index in
            index.map = new.map
            index.notebook?.pages[0] = new.page
            index.items = new.items
            index.covers = new.covers
            if let center = index.boardView?.center { index.boardView?.center = center.moved(move) }
        }
        let key = model.key(of: 0)
        if new.ink != model.drawing(for: key) {
            model.record(new.ink, for: key)
            model.showInk?(key, new.ink)
        }
        let there = Set(map.boxes.map(\.id))
        chosen.formIntersection(there)
        if chosen.isEmpty { isChoosing = false }
        if focus.map(there.contains) == false { focus = nil }
        if opened.map(there.contains) == false { opened = nil }
        if connecting.map(there.contains) == false { connecting = nil }
        if fills.map(there.contains) == false { fills = nil }
    }

    /// The paper is light or dark now, and so is everything on it.
    func paperChanged() { if paperInk != artist.ink { draw(map) } }

    private var paperInk: MapInk { model.map { MapInk(on: $0.look(of: 0).tint) } ?? artist.ink }

    private func draw(_ map: MindMap) {
        artist = MapArtist(map, ink: paperInk, known: known, inside: inside, covers: test?.covers(on: map) ?? [:], isTest: test != nil, old: artist.boxes)
    }

    private var history: UndoManager? { model.flatMap { $0.history?($0.key(of: 0)) } }

    private func allowUndo(to old: State) {
        allowUndo(to: old, without: scribble)
        if scribble != nil, let model { model.skipScribble(on: model.key(of: 0)) }
    }

    private func allowUndo(to old: State, without scribble: PKStroke.Mark?) {
        var old = old
        old.ink = old.ink.without(scribble)
        history?.registerUndo(withTarget: self) { map in
            MainActor.assumeIsolated {
                map.dropNaming()
                guard let now = map.state else { return }
                map.set(old)
                map.allowUndo(to: now, without: scribble)
            }
        }
    }

    // MARK: Writing beside the boxes

    /// What is written beside a box moves with it. When the box goes out of
    /// sight the writing does too, and it comes back with the box.
    private func follow(from old: MapPlan, to new: MapPlan, _ shift: CGSize, _ state: inout State) {
        let strokes = state.ink.strokes
        let things = strokes.map(\.renderBounds) + state.items.map(\.shownRect) + state.covers.map(\.rect)
        let hidden = Set(state.map.boxes.map(\.id)).subtracting(new.rects.keys)
        let back = state.map.boxes.filter { $0.tucked != nil && new.rects[$0.id] != nil }
        var moves: [UUID: CGSize] = [:]
        for (id, rect) in old.rects {
            guard let place = new.rects[id] else { continue }
            moves[id] = CGSize(width: place.minX - rect.minX, height: place.minY - rect.minY)
        }
        let isStill = shift == .zero && moves.values.allSatisfy { abs($0.width) < 0.01 && abs($0.height) < 0.01 }
        guard !back.isEmpty || (!things.isEmpty && (!isStill || !hidden.isDisjoint(with: old.rects.keys))), let folder = model?.folder else { return }

        let owners = MapNeighbours.owners(of: things, boxes: old.rects)
        var tucked: [UUID: (ink: [PKStroke], items: [PageItem], covers: [Cover])] = [:]
        func move(of number: Int) -> CGSize { owners[number].flatMap { moves[$0] } ?? shift }
        /// The box that takes this thing out of sight, and where it lay.
        func hiding(_ number: Int) -> (id: UUID, corner: CGSize)? {
            guard let id = owners[number], hidden.contains(id), let rect = old.rects[id] else { return nil }
            return (id, CGSize(width: -rect.minX, height: -rect.minY))
        }

        var ink: [PKStroke] = [], items: [PageItem] = [], covers: [Cover] = []
        // The same ink again would only make the paper blink.
        var isOther = false
        for (number, stroke) in strokes.enumerated() {
            if let (id, corner) = hiding(number) {
                tucked[id, default: ([], [], [])].ink.append(stroke.moved(corner))
                isOther = true
                continue
            }
            let way = move(of: number), isMoved = abs(way.width) > 0.01 || abs(way.height) > 0.01
            ink.append(isMoved ? stroke.moved(way) : stroke)
            if isMoved { isOther = true }
        }
        for (place, item) in state.items.enumerated() {
            let number = strokes.count + place
            if let (id, corner) = hiding(number) { tucked[id, default: ([], [], [])].items.append(item.moved(corner)) } else { items.append(item.moved(move(of: number))) }
        }
        for (place, cover) in state.covers.enumerated() {
            let number = strokes.count + state.items.count + place
            if let (id, corner) = hiding(number) { tucked[id, default: ([], [], [])].covers.append(cover.moved(corner)) } else { covers.append(cover.moved(move(of: number))) }
        }

        for (id, things) in tucked {
            let file = things.ink.isEmpty ? nil : try? folder.addItemFile(
                PKDrawing(strokes: things.ink).dataRepresentation(), kind: "writing", type: "ink"
            )
            if file == nil, !things.ink.isEmpty {
                // It could not be kept elsewhere, so it stays in sight.
                let corner = old.rects[id]?.origin ?? .zero
                ink += things.ink.map { $0.moved(CGSize(width: corner.x + shift.width, height: corner.y + shift.height)) }
            }
            state.map.change(id) { $0.tucked = MapBox.Tucked(ink: file, items: things.items, covers: things.covers) }
        }
        for box in back {
            guard let tucked = box.tucked, let rect = new.rects[box.id] else { continue }
            let corner = CGSize(width: rect.minX, height: rect.minY)
            if let file = tucked.ink {
                // What can't be read stays with the box for another time.
                guard let data = try? Data(contentsOf: folder.url.appending(path: file)), let drawing = try? PKDrawing(data: data) else { continue }
                ink += drawing.strokes.map { $0.moved(corner) }
                isOther = true
            }
            items += tucked.items.map { $0.moved(corner) }
            covers += tucked.covers.map { $0.moved(corner) }
            state.map.change(box.id) { $0.tucked = nil }
        }
        if isOther { state.ink = PKDrawing(strokes: ink) }
        state.items = items
        state.covers = covers
    }

    // MARK: Choosing

    /// The menu comes beside the chosen boxes.
    /// - Parameter seconds: time to choose another one before it comes.
    func offer(after seconds: Double = 0) {
        // Whoever wants more than one is not done yet.
        guard !chosen.isEmpty, !isChoosing || chosen.count > 1, test == nil, !isFixed, !isRead else { return }
        isOffered = true
        offering?.cancel()
        offering = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, naming == nil, connecting == nil else { return }
            onMenu?()
        }
    }

    func withdrawOffer() {
        isOffered = false
        offering?.cancel()
    }

    /// The first tap on a box chooses it and brings its menu, the second one is
    /// for its name.
    /// - Parameter isPen: whoever holds the pencil wants no keyboard, so the
    ///   second tap lets go of the box.
    func tapped(_ id: UUID?, isPen: Bool = false) {
        LastSteps.note("tapped \(id == nil ? "empty paper" : "a box")\(isPen ? " with the pencil" : "")")
        let wasNaming = naming != nil
        endNaming()
        guard let id, map[id] != nil else {
            pen.forgetLast()
            return stopChoosing()
        }
        if let from = connecting {
            if goesUnder {
                // Its own branch can't hold it. Then the hint stays.
                guard from == id || map.canMove([from], under: id) else { return }
                connecting = nil
                if from != id { _ = put([from], under: id) }
                return
            }
            connecting = nil
            guard from != id else { return }
            connect(from, id)
        } else if isChoosing {
            chosen.formSymmetricDifference([id])
            offer(after: 0.7)
        } else if isPen, chosen == [id] {
            chosen = []
        } else if chosen == [id], isOffered, !wasNaming {
            // Without a name there is none to change, so all of it opens.
            if let box = map[id], box.title.isEmpty, !box.parts.isEmpty { open(id) } else { rename(id) }
        } else {
            chosen = [id]
            offer()
        }
    }

    /// With a loop around them.
    func choose(in rect: CGRect) {
        endNaming()
        let found = plan.rects.filter { $0.value.intersects(rect) }
        // Those that are inside, or else the ones it touches.
        let inside = found.filter { rect.contains(CGPoint(x: $0.value.midX, y: $0.value.midY)) }
        chosen.formUnion((inside.isEmpty ? found : inside).keys)
        isChoosing = chosen.count > 1
        offer()
    }

    /// Goes to a box from a list.
    func choose(_ id: UUID) {
        stopChoosing()
        guard map[id] != nil else { return }
        chosen = [id]
        show([id])
    }

    func choose(_ ids: Set<UUID>) {
        endNaming()
        connecting = nil
        chosen = ids.filter { plan.rects[$0] != nil }
        isChoosing = chosen.count > 1
        offer()
    }

    func stopChoosing() {
        endNaming()
        isChoosing = false
        connecting = nil
        chosen = []
    }

    /// The arrow keys: to the nearest box on that side.
    func step(_ x: CGFloat, _ y: CGFloat) {
        guard let from = chosen.first ?? Optional(map.middle.id), let rect = plan.rects[from] else { return }
        if chosen.isEmpty {
            chosen = [from]
            return
        }
        let start = CGPoint(x: rect.midX, y: rect.midY)
        let near = plan.rects.filter { $0.key != from }.compactMap { id, rect -> (id: UUID, distance: CGFloat)? in
            let way = CGPoint(x: rect.midX - start.x, y: rect.midY - start.y)
            let ahead = way.x * x + way.y * y, aside = abs(way.x * y) + abs(way.y * x)
            return ahead > 1 && aside < ahead * 2.5 ? (id, ahead + aside * 1.5) : nil
        }
        if let next = near.min(by: { $0.distance < $1.distance }) { chosen = [next.id] }
    }

    // MARK: Into a box

    /// The box that the "+" of the pens is about: the chosen one, or the one
    /// that someone wrote in last.
    var target: MapBox? {
        guard test == nil, !isFixed, !isRead, chosen.count < 2, let box = one ?? map[pen.last], plan.rects[box.id] != nil else { return nil }
        return box
    }

    /// Below everything that is in it, also below what was written there.
    func add(_ new: [MapPart], to id: UUID) {
        guard let box = map[id], !new.isEmpty else { return }
        let ink = pen.takeIn(id), isClosed = map.isClosed(box)
        change(ink: ink?.left) { $0.change(id) {
            if isClosed { $0.isClosed = false }
            $0.parts += [ink?.part].compactMap(\.self) + new
        } }
        pen.fit(id, on: self)
        show([id])
    }

    func addPicture(_ data: Data, name: String, to id: UUID) throws {
        guard let picture = ItemPicture.made(from: data) else { throw SubjectFileError.noPicture(name) }
        guard let file = try model?.folder.addItemFile(picture.data, kind: "picture", type: "jpg") else { return }
        add([MapPart(.picture(file: file, source: nil), size: picture.size)], to: id)
    }

    // MARK: New boxes and names

    /// - Parameter types: with the keyboard, also for someone with a pencil.
    func addChild(of id: UUID? = nil, types: Bool = false) {
        let parent = id ?? target?.id ?? map.middle.id
        begin(types: types) { $0.add(MapBox(title: ""), under: parent) }
    }

    /// The middle has nobody beside it, so it gets a branch.
    func addNeighbour(of id: UUID, types: Bool = false) { begin(types: types) { $0.add(MapBox(title: ""), beside: id) } }

    /// In a list: the line after another one.
    func addLine(after id: UUID) { begin(types: true) { $0.addLine(after: id) } }

    /// Moves a line. While someone types in it, that is one step for “Undo”
    /// together with the words.
    func arrange(_ id: UUID, _ change: (inout MindMap) -> Void) {
        if naming?.box == id { apply(change) } else { self.change(change) }
    }

    /// With a pencil there is room to write in it. Otherwise someone types its
    /// name.
    private func begin(types: Bool, _ add: (inout MindMap) -> UUID) {
        endNaming()
        let before = state
        var new: UUID?
        if !types, style == .map, model?.tools.allowsFinger == false {
            let room = MapPen.room(at: pen.scale)
            change { map in
                let id = add(&map)
                map.change(id) { $0.room = room }
                new = id
            }
            if let new { chosen = [new] }
            return
        }
        apply { new = add(&$0) }
        guard let new else { return }
        beforeNaming = before
        naming = Naming(box: new, isNew: true)
        chosen = [new]
    }

    func rename(_ id: UUID) {
        endNaming()
        guard map[id] != nil else { return }
        beforeNaming = state
        naming = Naming(box: id, isNew: false)
        chosen = [id]
    }

    /// What is in the field now.
    @ObservationIgnored var typed: String?

    func endNaming() {
        guard let naming, let before = beforeNaming else { return }
        self.naming = nil
        beforeNaming = nil
        let title = typed?.trimmingCharacters(in: .whitespacesAndNewlines)
        typed = nil
        if naming.isNew, title?.isEmpty != false {
            set(before)
            return
        }
        apply { $0.change(naming.box) { $0.title = title ?? $0.title } }
        if map != before.map { allowUndo(to: before) }
    }

    /// Without the name that someone has just typed.
    private func dropNaming() {
        guard naming != nil, let before = beforeNaming else { return }
        naming = nil
        typed = nil
        beforeNaming = nil
        set(before)
    }

    // MARK: Moving

    /// The next tap on a box takes this one under it. Dropping it there does
    /// the same.
    func putsUnder(_ id: UUID) {
        stopChoosing()
        connecting = id
        goesUnder = true
    }

    /// - Parameter move: how far, for a map that someone arranges by hand.
    func drop(_ ids: Set<UUID>, _ drop: MapDrop?, by move: CGSize) {
        LastSteps.note("moved \(ids.count) boxes by \(Int(move.width)), \(Int(move.height))")
        note = nil
        if case .onto(let target)? = drop, put(ids, under: target) || map.isTidy { return }
        if !map.isTidy {
            change { $0.shift(ids, by: move) }
        } else if let drop {
            change { $0.drop(ids, drop) }
        }
    }

    /// It says so, with the way back: nobody is asked first.
    private func put(_ ids: Set<UUID>, under target: UUID) -> Bool {
        let moved = map.tops(of: ids)
        guard map.canMove(ids, under: target), moved.contains(where: { $0.parent != target || $0.isLoose == true }) else { return false }
        change { $0.move(ids, under: target) }
        let name = map[target]?.shownName ?? ""
        note = if moved.count == 1, let one = moved.first { L("“\(one.shownName)” is under “\(name)” now") } else { L("\(moved.count) boxes are under “\(name)” now") }
        return true
    }

    /// Two fingers, or the corner of a box. In a box that is no larger than its
    /// content the height goes on following that.
    func resize(_ id: UUID, to rect: CGRect, room: CGSize) {
        LastSteps.note("resized a box to \(Int(rect.width)) × \(Int(rect.height))")
        guard let drawing = artist.boxes[id], !isFixed else { return }
        let content = drawing.sized(to: CGSize(width: room.width, height: 0)).size.size.height, hugs = room.height < content + 8 && map[id]?.isBare == false
        placed = map.isTidy ? nil : id
        defer { placed = nil }
        change { map in
            let center = map.center, isTidy = map.isTidy || id == map.middle.id
            map.change(id) {
                $0.room = CGSize(width: max(room.width, MapPen.least.width), height: hugs ? MapPen.least.height : max(room.height, MapPen.least.height))
                $0.isSized = true
                if !isTidy { $0.place = CGPoint(x: rect.midX - center.x, y: rect.midY - center.y) }
            }
        }
    }

    /// Again as large as what is in it, in both ways. From now on it follows
    /// that.
    func fitSize(_ ids: Set<UUID>) {
        LastSteps.note("fitted \(ids.count) boxes to their content")
        let rooms = ids.reduce(into: [UUID: Fitted]()) { $0[$1] = fitted($1) }
        let isTidy = map.isTidy
        change { map in
            for (id, new) in rooms {
                map.change(id) {
                    $0.isSized = nil
                    $0.room = new.room
                    // For its ink it needs the room on a tidy map too.
                    if isTidy, new.room != nil { $0.staysWritten = true }
                }
            }
        }
    }

    /// Whether one of them has empty room, or a size that someone gave it.
    func canFit(_ ids: Set<UUID>) -> Bool {
        guard !isFixed else { return false }
        return ids.contains { id in
            guard let fitted = fitted(id), let box = map[id], let rect = plan.rects[id], var look = artist.boxes[id]?.look else { return false }
            if box.isSized == true { return true }
            (look.room, look.isSized) = (fitted.room, false)
            let new = MapBoxDrawing(look).size.size
            return new.width < rect.width - 4 || new.height < rect.height - 4
        }
    }

    /// The room that a box keeps when it is as large as its content: `nil` for
    /// one that finds its size alone.
    private struct Fitted { var room: CGSize? }

    /// - Returns: `nil` for a box without anything in it.
    private func fitted(_ id: UUID) -> Fitted? {
        guard let box = map[id], let rect = plan.rects[id], let drawing = artist.boxes[id] else { return nil }
        let ink = id == map.middle.id ? .zero : contentRoom(in: rect), hasInk = ink.width > 0 && ink.height > 0
        guard !box.isBare || hasInk else { return nil }
        guard hasInk else {
            // By hand it keeps following its content, and a name alone has its
            // own shape.
            return Fitted(room: map.isTidy || box.parts.isEmpty || id == map.middle.id ? nil : MapPen.least)
        }
        let width = max(ink.width, box.isBare ? 0 : drawing.needed, MapPen.least.width)
        return Fitted(room: CGSize(width: width.rounded(.up), height: max(ink.height, MapPen.least.height).rounded(.up)))
    }

    /// Boxes are as high as what is in them, with their width and their upper
    /// left corner as they were. One that someone made this large stays so, and
    /// one with nothing but a name keeps its room to write.
    /// - Parameters:
    ///   - drawn: how high they were before the writing in them asked for more.
    ///   - keepsInk: the writing stays as it is, so a tidy map needs room for it
    ///     too.
    ///   - isDone: nobody writes in them now, so they are only as wide as what
    ///     is in them. Before that the room beside it is for the next word.
    func fit(_ ids: Set<UUID>, drawn: [UUID: CGFloat] = [:], keepsInk: Bool = false, isDone: Bool = false) {
        guard !isFixed, test == nil else { return }
        let rooms = ids.reduce(into: [UUID: CGSize]()) { rooms, id in
            guard let box = map[id], let rect = plan.rects[id], let drawing = artist.boxes[id], id != map.middle.id else { return }
            let ink = contentRoom(in: rect)
            if map.isTidy {
                if keepsInk || box.keepsWriting == true, ink.height > rect.height || ink.width > rect.width { rooms[id] = CGSize(width: max(ink.width, rect.width), height: max(ink.height, rect.height)) }
                return
            }
            guard let old = box.room, !map.isClosed(box) else { return }
            let isFree = (!box.parts.isEmpty || box.inside != nil) && box.isSized != true, own = isFree ? MapPen.least.height : drawn[id] ?? old.height
            // Below its content only what is ink counts.
            let height = max(own, ink.height > drawing.end ? ink.height : 0).rounded(.up)
            let width = isFree && isDone ? min(max(drawing.needed, ink.width, MapPen.least.width).rounded(.up), old.width) : old.width
            if abs(height - old.height) > 0.5 || abs(width - old.width) > 0.5 { rooms[id] = CGSize(width: width, height: height) }
        }
        guard !rooms.isEmpty else { return }
        let isTidy = map.isTidy
        change(ink: nil, isStep: false) { map in
            for (id, room) in rooms {
                map.change(id) {
                    $0.room = room
                    if isTidy { $0.staysWritten = true }
                }
            }
        }
    }

    /// How much of a box is taken by ink, and by what else lies on it.
    private func contentRoom(in rect: CGRect) -> CGSize {
        let ink = inkRoom(in: rect), things = (model?.items(on: 0).map(\.shownRect) ?? []) + (model?.index.covers.map(\.rect) ?? [])
        let inside = things.filter { rect.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        return inside.reduce(CGSize(width: ink.width, height: ink.height > 0 ? ink.height + 4 : 0)) {
            CGSize(width: max($0.width, $1.maxX - rect.minX + 8), height: max($0.height, $1.maxY - rect.minY + 12))
        }
    }

    /// How much of a box the ink in it needs, from its corner.
    func inkRoom(in rect: CGRect) -> CGSize {
        let ink = self.ink.map(\.renderBounds).filter { rect.contains(CGPoint(x: $0.midX, y: $0.midY)) }
        guard let right = ink.map(\.maxX).max(), let low = ink.map(\.maxY).max() else { return .zero }
        return CGSize(width: right - rect.minX + 8, height: low - rect.minY + 8)
    }

    /// What lies beside boxes and moves with them.
    func beside(_ ids: Set<UUID>) -> ItemLoad {
        guard let state else { return ItemLoad() }
        let ink = state.ink.strokes.map(\.renderBounds), owners = MapNeighbours.owners(of: ink + state.items.map(\.shownRect), boxes: plan.rects)
        var load = ItemLoad()
        for (number, owner) in owners.enumerated() where owner.map(ids.contains) == true {
            if number < ink.count { load.ink.insert(number) } else { load.items.insert(state.items[number - ink.count].id) }
        }
        return load
    }

    func connect(_ from: UUID, _ to: UUID) {
        change { $0.connect(from, to) }
        line = map.lines.first { Set([$0.from, $0.to]) == [from, to] }?.id
    }

    /// The first one takes in all the others.
    func joinChosen() {
        let boxes = map.rows(all: true).map(\.box.id).filter(chosen.contains)
        guard let first = boxes.first, boxes.count > 1 else { return }
        change { map in boxes.dropFirst().forEach { map.join($0, into: first) } }
        isChoosing = false
        chosen = [first]
        note = L("\(boxes.count) boxes are one now")
    }

    /// With everything below them. What is written beside them stays on the
    /// paper, and their cards stay in the deck.
    /// - Parameter ink: what is left of the writing, when some of it goes too.
    func takeOff(_ ids: Set<UUID>, ink: (([PKStroke]) -> [PKStroke])? = nil) {
        endNaming()
        let ids = ids.subtracting([map.middle.id])
        guard !ids.isEmpty, let before = state else { return }
        let gone = map.tops(of: ids).flatMap { map.branch(of: $0.id) }
        // Beside a folded box it is out of sight: that comes back first.
        if gone.contains(where: { $0.tucked != nil }) {
            apply { map in
                ids.forEach { map.reveal($0) }
                map.setFolded(false, Set(gone.map(\.id)))
            }
        }
        let hasCards = gone.contains { !$0.cards.isEmpty }
        apply(ink: ink) { $0.remove(ids) }
        allowUndo(to: before)
        note = hasCards ? L("\(gone.count) boxes deleted. The cards stay in the deck.") : L("\(gone.count) boxes deleted")
    }

    /// Also the way back from the note at the lower edge.
    func undo() {
        note = nil
        endNaming()
        _ = history
        model?.undo()
    }

    func redo() {
        note = nil
        _ = history
        model?.redo()
    }

    // MARK: How it looks

    /// Back on the map it shows the box that someone was at last.
    func setStyle(_ new: MapStyle) {
        guard new != style else { return }
        endNaming()
        let last = one?.id
        isChoosing = false
        connecting = nil
        style = new
        if new == .map, let last { show([last]) } else { chosen = [] }
    }

    /// - Parameter tint: `nil` for the colour of the box above.
    func setColour(_ tint: FolderTint?) {
        let ids = chosen
        change { map in ids.forEach { map.change($0) { $0.colourName = tint?.rawValue } } }
    }

    /// - Parameter id: `nil` for the whole map.
    func setShape(_ shape: MapShape?, below id: UUID?) {
        change { map in
            if let id { map.change(id) { $0.shape = shape } } else if let shape { map.shape = shape }
            // Otherwise the middle would keep one that nobody can see any more.
            if id == nil { map.change(map.middle.id) { $0.shape = nil } }
        }
    }

    func setTidy(_ isTidy: Bool) {
        let plan = plan
        change { if isTidy { $0.tidyUp() } else { $0.keepPlaces(plan) } }
        guard isTidy else { return }
        // The boxes went to other places, so all of them come into sight. The
        // paper has to know their places first.
        Task { [weak model] in model?.zoomBoard?(.all) }
    }

    /// All of them get one, or none.
    func toggleFrame(_ ids: Set<UUID>) {
        let isOn = !ids.allSatisfy { map[$0]?.isFramed == true }
        change { map in ids.forEach { map.change($0) { $0.isFramed = isOn } } }
    }

    // MARK: Looking

    func toggleFold(_ id: UUID) {
        let isFolded = map[id]?.isFolded == true
        change { $0.setFolded(!isFolded, [id]) }
    }

    /// Only its name, or everything in it.
    func toggleContent(_ id: UUID) {
        endNaming()
        guard let box = map[id] else { return }
        let isClosed = map.isClosed(box)
        change { $0.change(id) { $0.isClosed = !isClosed } }
    }

    func setFocus(_ id: UUID?) {
        focus = id
        guard let id else { return }
        if map[id]?.isFolded == true { change { $0.setFolded(false, [id]) } }
        show(Set(map.branch(of: id).map(\.id)))
    }

    /// Scrolls to boxes, also when they are folded away now.
    func show(_ ids: Set<UUID>) {
        if ids.contains(where: { plan.rects[$0] == nil }) { change { map in ids.forEach { map.reveal($0) } } }
        let rects = ids.compactMap { plan.rects[$0] }
        guard let first = rects.first else { return }
        model?.show(page: 0, rect: rects.dropFirst().reduce(first) { $0.union($1) })
    }

    func open(_ id: UUID) {
        endNaming()
        guard map[id] != nil else { return }
        chosen = [id]
        opened = id
    }

    func addWords(to id: UUID) {
        opensForWords = true
        open(id)
    }

    /// The cards of these boxes and of everything below them.
    func cards(below ids: Set<UUID>) -> [Int64] {
        var seen: Set<Int64> = []
        return map.tops(of: ids).flatMap { map.branch(of: $0.id) }.flatMap(allCards).filter { seen.insert($0).inserted }
    }

    /// The cards of these boxes only.
    func cards(in ids: Set<UUID>) -> [Int64] {
        var seen: Set<Int64> = []
        return map.boxes.filter { ids.contains($0.id) }.flatMap(allCards).filter { seen.insert($0).inserted }
    }

    /// Also those of the map that it holds.
    private func allCards(of box: MapBox) -> [Int64] { box.cards + (inside[box.id]?.cards ?? []) }

    func setKnown(_ new: [UUID: MapCards]) {
        guard new != known else { return }
        known = new
        draw(map)
    }

    /// How long a derivation is now. That is no step for “Undo”.
    func setLength(ofDerivation id: UUID, _ size: CGSize) {
        apply { $0.changeDerivation(id) { $0.size = size } }
    }

    // MARK: Maps in boxes

    /// Everything keeps its place: the room for them is there already.
    func setInside(_ new: [UUID: MapInside]) {
        guard new != inside else { return }
        inside = new
        draw(map)
    }

    /// Goes to the map in a box, or makes the one that is missing.
    func enter(_ id: UUID) {
        endNaming()
        if let source = map[id]?.inside ?? inside[id]?.source {
            model?.wish = .source(source)
        } else if let slide = map[id]?.slide, inside[id] != nil {
            model?.wish = .lectureMap(slide)
        }
    }

    /// - Parameter source: `nil` takes the map out. Its file stays.
    func setInside(_ source: PageItem.Source?, in id: UUID) {
        change { $0.put(source, in: id, withoutBranch: false) }
    }

    func addMap(in id: UUID, maps: SubjectMaps) throws {
        let file = try maps.create(name(for: id)) { _ in }
        setInside(try maps.lastingSource(of: file), in: id)
    }

    /// Everything below a box moves to a map of its own.
    func split(_ id: UUID, maps: SubjectMaps) throws {
        guard let model else { return }
        endNaming()
        // What is written beside folded boxes comes back to this paper.
        let branch = map.branch(of: id)
        let file = try maps.create(name(for: id)) { $0 = map.own(id, center: $0.center).untucked }
        model.save()
        try maps.copyFiles(Set(branch.dropFirst().flatMap { $0.parts.flatMap(\.files) }), from: model.folder, to: file)
        let source = try maps.lastingSource(of: file)
        let before = state
        apply { map in
            branch.dropFirst().forEach { map.reveal($0.id) }
            map.setFolded(false, Set(branch.map(\.id)))
        }
        apply { $0.put(source, in: id, withoutBranch: true) }
        if let before { allowUndo(to: before) }
        chosen = [id]
        note = L("\(branch.count - 1) boxes are on a map of their own now")
    }

    private func name(for id: UUID) -> String { SubjectFiles.cleaned(map[id]?.title ?? "") ?? L("Map") }

    // MARK: Testing

    /// Everything in the boxes is covered, and only the names are there.
    func setTest(_ new: MapTest?) {
        endNaming()
        style = .map
        found = nil
        chosen = []
        isChoosing = false
        connecting = nil
        focus = nil
        note = nil
        test = new
        draw(map)
    }

    func changeTest(_ change: (inout MapTest) -> Void) {
        guard var new = test else { return }
        change(&new)
        test = new
        draw(map)
    }
}

// MARK: Moving things

extension CGPoint {
    func moved(_ by: CGSize) -> CGPoint { CGPoint(x: x + by.width, y: y + by.height) }
}

private extension PKStroke {
    func moved(_ by: CGSize) -> PKStroke {
        guard by != .zero else { return self }
        var new = self
        new.transform = transform.concatenating(CGAffineTransform(translationX: by.width, y: by.height))
        return new
    }
}

private extension PageItem {
    func moved(_ by: CGSize) -> PageItem {
        var new = self
        new.rect = rect.offsetBy(dx: by.width, dy: by.height)
        return new
    }
}

private extension Cover {
    func moved(_ by: CGSize) -> Cover { Cover(id: id, page: page, rect: rect.offsetBy(dx: by.width, dy: by.height)) }
}

extension NotebookPage {
    /// Room for a map on a free page. Returns how far everything on it has to
    /// move, when the new paper comes above or to the left.
    mutating func grow(around bounds: CGRect?) -> CGSize {
        guard let bounds, let wide = width else { return .zero }
        let near: CGFloat = 1500, more: CGFloat = 4000
        var move = CGSize.zero
        if bounds.minX < near { move.width = more + (near - bounds.minX).rounded(.up) }
        if bounds.minY < near { move.height = more + (near - bounds.minY).rounded(.up) }
        added = CGSize(width: (added?.width ?? 0) + move.width, height: (added?.height ?? 0) + move.height)
        let end = CGPoint(x: bounds.maxX, y: bounds.maxY).moved(move)
        let size = CGSize(width: wide + move.width, height: height + move.height)
        width = end.x + near > size.width ? (end.x + more).rounded(.up) : size.width
        height = end.y + near > size.height ? (end.y + more).rounded(.up) : size.height
        return move
    }
}
