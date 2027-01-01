//
//  PageHands.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import UIKit

/// The fingers on a page. They pick things up, move them and change their
/// size, the same way for everything: a sticky note, a picture, handwriting, a
/// box of a map. What lies on a thing or beside a box comes along. From an
/// empty spot they draw a box around many things.
@MainActor
final class PageHands: NSObject {
    private enum Thing: Equatable { case item(UUID), box(UUID), picked, paper }

    /// For several things it is a frame around them.
    private struct Item {
        /// As the page has it until the fingers are up.
        var old: PageItem
        var start: PageItem
        var now: PageItem
        var load: ItemLoad
        var wasChosen: Bool
        /// Its ink is off the paper. Handwriting waits for the first step: a
        /// hand that only rests on it must not touch it.
        var isUp = true
    }

    /// Grows from an empty spot around the strokes and objects to select.
    private struct Area {
        var finder: AreaFinder
        var rect: CGRect?
        var load = ItemLoad()
        var hasBoxes = false
    }

    let grip = GripRecognizer()
    private weak var page: PageView?
    private let model: DocumentModel
    private let map: MapView?
    /// Below the fingers, before it is clear what they want.
    private var found: Thing?
    private var held: Thing?
    private var item: Item?
    /// Another page below the finger. What it holds goes there.
    private var target: PageView?
    private var area: Area?
    /// The writing below the finger, as places in the ink.
    private var under: Set<Int> = []
    private var turn = 0
    /// Points on the screen beside a thin line.
    static let reach: CGFloat = 14
    private static let beside: CGFloat = 130
    private var link: CADisplayLink?

    init(page: PageView, model: DocumentModel, map: MapView?) {
        self.page = page
        self.model = model
        self.map = map
        super.init()
        grip.allowedTouchTypes = MapView.hands
        grip.find = { [weak self] in self?.find($0) }
        grip.mayHold = { [weak self] in self?.mayHold() ?? false }
        grip.addTarget(self, action: #selector(gripped))
        grip.delegate = self
        page.addGestureRecognizer(grip)
    }

    /// The pen writes now. What the hand on the paper has started is over.
    func penCameDown() {
        guard grip.state != .possible || grip.grip != nil else { return }
        grip.isEnabled = false
        grip.isEnabled = true
    }

    /// The pen is above the paper, so a finger that has done nothing yet is
    /// the hand that writes.
    func penIsNear() {
        guard let now = grip.grip, !now.hasMoved, !grip.isPencil, found == .paper || held == .picked else { return }
        penCameDown()
    }

    func holds(_ id: UUID) -> Bool { item.map { $0.old.id == id || $0.load.items.contains(id) } ?? false }
    /// The held item as it looks now.
    var shownItem: PageItem? { item?.now }
    /// The frame around several things, while a finger has it.
    var shownFrame: CGRect? { held == .picked ? item?.now.rect : nil }

    /// With the lasso in the hand, the pencil moves what has a frame.
    func takesPencil(_ takes: Bool) {
        let types = takes ? MapView.hands + [NSNumber(value: UITouch.TouchType.pencil.rawValue)] : MapView.hands
        if grip.allowedTouchTypes != types { grip.allowedTouchTypes = types }
    }

    func isFrame(at point: CGPoint) -> Bool { frame(at: [point]).map { !$0.hold.isBeside } ?? false }

    // MARK: What is there

    private func find(_ points: [CGPoint]) -> Grip.Hold? {
        guard let page, page.scale > 0, model.map?.isFixed != true else { return nil }
        // Someone who only reads can still draw a box around a piece.
        if model.mode == .read, model.canHighlight { return held == nil && points.count == 1 ? take(.paper, Grip.Hold(isChosen: false)) : nil }
        guard model.mode == .write else { return nil }
        if held == nil, page.hasLasso, grip.isPencil || model.tools.allowsFinger {
            // Everything beside the frame belongs to the next loop.
            guard let one = frame(at: points), !one.hold.isBeside else { return nil }
            return take(one.thing, one.hold)
        }
        guard page.handIsFree else { return nil }
        let screen = page.screen
        if let held {
            // Another finger can only help the first one.
            switch held {
            case .item, .picked: return item.flatMap { .at(points, page.onScreen($0.now.rect), isChosen: true, points: [], screen: screen) }
            case .box, .paper: return nil
            }
        }
        found = nil
        let typed = model.typing?.item, all = model.items(on: page.number).filter { $0.id != typed }, framed = frame(at: points)
        if let framed, !framed.hold.isBeside { return take(framed.thing, framed.hold) }
        // The highest one.
        for item in all.reversed() where item.id != model.chosenItem {
            if let hold = Grip.Hold.at(points, page.onScreen(item.rect), isChosen: false, points: [], screen: screen) { return take(.item(item.id), hold) }
        }
        if let one = map?.hold(at: points, screen: screen) { return take(.box(one.id), one.hold) }
        // Writing or an empty spot: which one is asked only when the finger
        // stays, or every touch would wait for the answer. A finger that draws
        // has its own use for both.
        if points.count == 1, !model.tools.allowsFinger { return take(.paper, Grip.Hold(isChosen: false)) }
        return framed.flatMap { take($0.thing, $0.hold) }
    }

    /// What has a frame already, if the fingers are on it or close to it.
    private func frame(at points: [CGPoint]) -> (thing: Thing, hold: Grip.Hold)? {
        guard let page, model.mode == .write else { return nil }
        let thing: Thing, rect: CGRect
        if let picked = model.picked {
            guard picked.page == page.number else { return nil }
            (thing, rect) = (.picked, picked.rect)
        } else if let item = model.item(model.chosenItem), item.page == page.number, item.id != model.typing?.item {
            (thing, rect) = (.item(item.id), item.rect)
        } else {
            return nil
        }
        return Grip.Hold.at(points, page.onScreen(rect), isChosen: true, points: SizePoint.allCases, screen: page.screen).map { (thing, $0) }
    }

    /// Printed words are selected one by one, by another gesture. Everything
    /// else can be held.
    private func mayHold() -> Bool {
        guard found == .paper, let page, let place = grip.grip?.place else { return true }
        guard !grip.isPalm, page.handIsFree else { return false }
        let point = page.onPaper(place)
        under = model.mode == .write ? model.writing(at: point, on: page.number, reach: Self.reach / page.scale) : []
        guard under.isEmpty || model.isOnlyMarker(under, on: page.number) else { return true }
        return !model.canHighlight || model.words(from: point, to: point, on: page.number) == nil
    }

    private func take(_ thing: Thing, _ hold: Grip.Hold) -> Grip.Hold? {
        found = thing
        return hold
    }

    // MARK: Moving

    @objc private func gripped(_ gesture: GripRecognizer) {
        guard let grip = gesture.grip else { return end(isDone: false, nil) }
        switch gesture.state {
        case .began: begin(grip)
        case .changed: change(grip)
        case .ended: end(isDone: true, grip)
        default: end(isDone: false, grip)
        }
    }

    private func begin(_ grip: Grip) {
        guard let found, let page else { return }
        held = found
        turn = grip.turn
        // Another thing is chosen now, and someone who typed is done.
        model.endTyping()
        switch found {
        case .item(let id):
            guard let one = model.item(id) else { return held = nil }
            let wasChosen = model.chosenItem == id, load = model.load(on: one)
            item = Item(old: one, start: one, now: one, load: load, wasChosen: wasChosen)
            if !wasChosen {
                model.map?.stopChoosing()
                model.chosenItem = id
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            page.frame(one)
            page.pickUp(load)
        case .picked:
            guard let picked = model.picked else { return held = nil }
            pickUp(picked, wasChosen: true, on: page)
        case .paper where !under.isEmpty:
            model.map?.stopChoosing()
            var load = ItemLoad()
            load.ink = under
            model.pick(load, on: page.number)
            guard let picked = model.picked else { return held = nil }
            held = .picked
            pickUp(picked, wasChosen: false, on: page)
        case .paper:
            model.stopChoosing()
            model.map?.stopChoosing()
            let isWritable = model.mode == .write
            area = Area(finder: AreaFinder(
                strokes: isWritable ? model.drawing(for: page.key).strokes : [], items: isWritable ? model.items(on: page.number) : []
            ))
            page.show(area: Self.spot(at: page.onPaper(grip.place), scale: page.scale), parts: [])
        case .box(let id):
            model.stopChoosing()
            if grip.part == .whole {
                map?.begin(id, at: grip.start, now: grip.place)
                page.pickUp(model.map?.beside(map?.carried ?? []) ?? ItemLoad(), boxes: map?.carried ?? [])
            } else {
                map?.beginSizing(id, grip)
                page.hideOutline()
                // What is written in it goes along with its upper left corner.
                if map?.movesCorner == true { page.pickUp(model.map?.beside([id]) ?? ItemLoad()) }
            }
        }
        if grip.part == .whole { startScrolling() }
        change(grip)
    }

    private func pickUp(_ picked: Picked, wasChosen: Bool, on page: PageView) {
        let frame = PageItem(page: picked.page, rect: picked.rect, content: .picture(file: "", source: nil)), load = model.load(of: picked)
        item = Item(old: frame, start: frame, now: frame, load: load, wasChosen: wasChosen, isUp: false)
        page.frame(picked)
    }

    /// So that someone sees that the finger can go now.
    private static func spot(at point: CGPoint, scale: CGFloat) -> CGRect {
        let side = 88 / max(scale, 0.01)
        return CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
    }

    private func change(_ grip: Grip) {
        guard let held, let page else { return }
        if grip.turn != turn {
            turn = grip.turn
            if let now = item?.now { item?.start = now }
        }
        switch held {
        case .box:
            if grip.part == .whole {
                map?.move(to: grip.place)
                page.carry(CGAffineTransform(translationX: grip.move.width / page.scale, y: grip.move.height / page.scale))
            } else {
                map?.size(grip)
                if let map, map.movesCorner { page.carry(map.cornerMove) }
            }
        case .paper:
            guard var area, grip.hasMoved || area.rect != nil else { return }
            let from = page.onPaper(grip.start), to = page.onPaper(grip.place)
            let rect = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))
                .intersection(page.paper)
            guard !rect.isNull, rect != area.rect else { return }
            let old = area.load
            area.rect = rect
            area.load = area.finder.load(in: rect)
            self.area = area
            let boxes = model.map.map { $0.plan.rects.values.filter(rect.intersects) } ?? []
            page.show(area: rect, parts: !boxes.isEmpty ? boxes : area.load == old && !area.hasBoxes ? nil : area.finder.rects(of: area.load))
            self.area?.hasBoxes = !boxes.isEmpty
        case .item, .picked:
            guard var item else { return }
            target = grip.part == .whole && grip.hasMoved ? page.onOther?(grip.place) : nil
            page.reaches(beyond: target != nil)
            let move = CGSize(width: grip.move.width / page.scale, height: grip.move.height / page.scale), paper = page.paper
            switch grip.part {
            case .point(let point): item.now = item.start.resized(from: point, by: move, on: paper)
            case .both:
                let way = grip.way(isStrict: item.start.hasShape)
                item.now = way == .both ? item.start.scaled(by: grip.factor, moved: move, on: paper)
                    : item.start.stretched(way, by: grip.growth / page.scale, moved: move, on: paper)
            case .whole, nil: item.now = item.start.moved(by: move, on: target == nil ? paper : .infinite)
            }
            guard item.now != self.item?.now else { return }
            if !item.isUp {
                item.isUp = true
                page.pickUp(item.load)
            }
            self.item = item
            if held == .picked {
                page.moveFrame(to: item.now.rect)
            } else {
                // Words that got other lines are drawn anew.
                let isDrawnAgain = grip.part != .whole && item.now.text != nil
                page.show(held: item.now, from: item.old, isDrawnAgain: isDrawnAgain)
            }
            page.carry(item.now.way(from: item.old))
        }
    }

    private func end(isDone: Bool, _ grip: Grip?) {
        link?.invalidate()
        link = nil
        guard let held, let page else { return }
        self.held = nil
        let target = isDone ? target : nil
        self.target = nil
        switch held {
        case .box:
            // Then nobody has to be told how it works.
            if isDone, grip?.hasMoved == true { UserDefaults.standard.set(true, forKey: MapPenModel.Keys.hands) }
            map?.end(isDropped: isDone)
            map?.endSizing(isDone: isDone)
        case .paper:
            let area = area
            self.area = nil
            page.show(area: nil, parts: [])
            guard isDone, let area else { break }
            if let rect = area.rect {
                pick(area.load, in: rect, on: page)
            } else if let grip, model.mode == .write {
                page.showPaperMenu(at: grip.place)
            }
        case .picked:
            guard let item else { break }
            self.item = nil
            let isMoved = isDone && item.now != item.old
            if let target, let picked = model.picked {
                hand(picked, item, from: page, to: target)
                break
            }
            // Its ink can have become type meanwhile.
            if isMoved, let picked = model.picked {
                model.move(picked, by: item.now.way(from: item.old))
                // It has another place now, so the readers look again later.
                if let map = model.map { map.pen.inkChanged() } else { model.liveType?.wrote(on: page.number) }
                UserDefaults.standard.set(true, forKey: DocumentModel.Keys.hands)
            } else if !isDone, !item.wasChosen {
                // It was the hand that writes.
                model.stopChoosing()
            }
            page.frame(model.picked)
            if isDone, !isMoved { page.showPickMenu() }
        case .item(let id):
            guard let item else { break }
            self.item = nil
            let isMoved = isDone && item.now != item.old
            if let target, let one = model.item(id) {
                hand(Picked(page: page.number, items: [id], rect: one.rect), item, from: page, to: target)
                break
            }
            // Writing can have become type meanwhile, so what lies on it is
            // looked up again.
            if isMoved, model.item(id) != nil { model.change(item.now, with: model.load(on: item.old)) }
            page.letGo(id, model.item(id) ?? item.old)
            // Held without a move: someone wants to do something with it.
            if isDone, !isMoved, !item.wasChosen {
                model.addsMore = true
                page.showItemMenu()
            }
        }
        page.putDown(isDone: isDone)
    }

    /// It stays where the finger let it go, as far as it fits on that page.
    private func hand(_ picked: Picked, _ item: Item, from page: PageView, to target: PageView) {
        let rect = item.now.rect, corner = target.onPaper(target.convert(page.onScreen(rect).origin, from: page))
        let place = PageItem.inside(CGRect(origin: corner, size: rect.size), of: target.paper)
        let way = item.now.way(from: item.old).concatenating(CGAffineTransform(translationX: place.minX - rect.minX, y: place.minY - rect.minY))
        model.hand(picked, to: target.number, by: way)
        page.handOver(item.load.items.union(picked.items))
        model.liveType?.wrote(on: target.number)
        UserDefaults.standard.set(true, forKey: DocumentModel.Keys.hands)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Boxes of a map first: what is beside them comes along with them.
    private func pick(_ load: ItemLoad, in rect: CGRect, on page: PageView) {
        UserDefaults.standard.set(true, forKey: DocumentModel.Keys.hands)
        if let map = model.map, map.plan.rects.values.contains(where: rect.intersects) { return map.choose(in: rect) }
        pick(load, looped: rect, on: page)
    }

    /// On a slide, what is printed there counts too: without writing in it, the
    /// loop itself is the piece.
    private func pick(_ load: ItemLoad, looped area: CGRect, on page: PageView) {
        let piece = model.printed(in: area, on: page.number, hasWriting: !load.isEmpty)
        if load.isEmpty, let piece { return page.choose(piece) }
        page.opensMenu = !load.isEmpty
        model.pick(load, on: page.number)
        // Read first, then changed: both at once stops the app.
        if let piece, let rect = model.picked?.rect { model.picked?.area = rect.union(piece.rect) }
    }

    /// The same with a loop.
    func pick(in loop: CGPath) {
        guard let page else { return }
        model.endTyping()
        model.stopChoosing()
        if let map = model.map {
            map.stopChoosing()
            let boxes = map.plan.rects.filter { loop.contains(CGPoint(x: $0.value.midX, y: $0.value.midY)) }
            if !boxes.isEmpty { return map.choose(Set(boxes.keys)) }
        }
        let load = AreaFinder(strokes: model.drawing(for: page.key).strokes, items: model.items(on: page.number)).load(in: loop)
        pick(load, looped: loop.boundingBoxOfPath, on: page)
    }

    // MARK: At the edge of the screen

    private func startScrolling() {
        link?.invalidate()
        let new = CADisplayLink(target: self, selector: #selector(scroll))
        new.add(to: .main, forMode: .common)
        link = new
    }

    @objc private func scroll() {
        guard let page, page.window != nil, held != nil else {
            link?.invalidate()
            link = nil
            return
        }
        guard let grip = grip.grip, let seen = page.seen, grip.part == .whole, grip.hasMoved else { return }
        let place = grip.place
        var by = Self.speed(at: place, in: seen)
        // Behind the edge of its page is the next one, or nothing. Its own page
        // stays on the screen.
        let order = model.layout.order, own = order.firstIndex(of: page.number)
        let hasNext = item != nil && own.map { order.indices.contains($0 + (by.y < 0 ? -1 : 1)) } == true
        let beside = hasNext ? max(seen.height * 0.5, Self.beside) : Self.beside
        if by.x < 0 ? seen.minX < page.bounds.minX - Self.beside : seen.maxX > page.bounds.maxX + Self.beside { by.x = 0 }
        if by.y < 0 ? seen.minY < -beside : seen.maxY > page.bounds.maxY + beside { by.y = 0 }
        // The paper moves below the finger, so the thing goes on with it.
        if by != .zero, page.onScroll?(by) != .zero { self.grip.update() }
    }

    static func speed(at place: CGPoint, in seen: CGRect) -> CGPoint {
        let edge: CGFloat = 60, most: CGFloat = 12
        func speed(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            if value < low + edge { return -min((low + edge - value) / edge, 1) * most }
            if value > high - edge { return min((value - high + edge) / edge, 1) * most }
            return 0
        }
        return CGPoint(x: speed(place.x, seen.minX, seen.maxX), y: speed(place.y, seen.minY, seen.maxY))
    }
}

extension PageHands: UIGestureRecognizerDelegate {
    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let page else { return false }
        // Buttons and the field that someone types in have their own touches.
        guard !(touch.view is UIControl), !page.isTyping(at: touch), !MapView.isPalm(touch) else { return false }
        // The others ask right after this whether they have to wait.
        if grip.grip == nil {
            found = nil
            _ = find([touch.location(in: page)])
        }
        return true
    }

    /// Scrolling and zooming wait until it is clear that nothing is held. So
    /// does a finger that draws.
    func gestureRecognizer(_: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        if other === page?.canvas.drawingGestureRecognizer { return model.tools.allowsFinger }
        // On paper the first one to know wins, or scrolling would be late.
        if found == .paper || other is EdgePull { return false }
        return other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer
    }
}
