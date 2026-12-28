//
//  PageHands.swift
//  SubjectsFeature
//

import Handwriting
import PencilKit
import UIKit

/// The fingers on a page. They pick things up, move them and change their
/// size, the same way for everything: a sticky note, a picture, a box of a map.
/// What lies on a thing or beside a box comes along.
@MainActor
final class PageHands: NSObject {
    private enum Thing: Equatable { case item(UUID), box(UUID) }

    private struct Item {
        /// As the page has it until the fingers are up.
        var old: PageItem
        var start: PageItem
        var now: PageItem
        var load: ItemLoad
        var wasChosen: Bool
    }

    let grip = GripRecognizer()
    private weak var page: PageView?
    private let model: DocumentModel
    private let map: MapView?
    /// Below the fingers, before it is clear what they want.
    private var found: Thing?
    private var held: Thing?
    private var item: Item?
    private var turn = 0
    private var link: CADisplayLink?

    init(page: PageView, model: DocumentModel, map: MapView?) {
        self.page = page
        self.model = model
        self.map = map
        super.init()
        grip.allowedTouchTypes = MapView.hands
        grip.find = { [weak self] in self?.find($0) }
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

    func holds(_ id: UUID) -> Bool { item.map { $0.old.id == id || $0.load.items.contains(id) } ?? false }
    /// The held item as it looks now.
    var shownItem: PageItem? { item?.now }

    // MARK: What is there

    private func find(_ points: [CGPoint]) -> Grip.Hold? {
        guard let page, page.scale > 0, model.mode == .write, page.handIsFree else { return nil }
        let screen = page.screen
        if let held {
            // Another finger can only help the first one.
            switch held {
            case .item: return item.flatMap { .at(points, page.onScreen($0.now.rect), isChosen: true, corners: [], screen: screen) }
            case .box: return nil
            }
        }
        found = nil
        let typed = model.typing?.item, all = model.items(on: page.number).filter { $0.id != typed }
        var beside: (Thing, Grip.Hold)?
        if let chosen = all.first(where: { $0.id == model.chosenItem }),
           let hold = Grip.Hold.at(points, page.onScreen(chosen.rect), isChosen: true, corners: PageItem.Corner.allCases, screen: screen) {
            if hold.isBeside { beside = (.item(chosen.id), hold) } else { return take(.item(chosen.id), hold) }
        }
        // The highest one.
        for item in all.reversed() where item.id != model.chosenItem {
            if let hold = Grip.Hold.at(points, page.onScreen(item.rect), isChosen: false, corners: [], screen: screen) { return take(.item(item.id), hold) }
        }
        if let one = map?.hold(at: points, screen: screen) { return take(.box(one.id), one.hold) }
        return beside.flatMap { take($0.0, $0.1) }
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
        case .box(let id):
            model.chosenItem = nil
            if grip.part == .whole {
                map?.begin(id, at: grip.start, now: grip.place)
                page.pickUp(model.map?.beside(map?.carried ?? []) ?? ItemLoad(), boxes: map?.carried ?? [])
            } else {
                map?.beginSizing(id, isPinch: grip.part == .both)
                page.hideOutline()
            }
        }
        if grip.part == .whole { startScrolling() }
        change(grip)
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
            }
        case .item:
            guard var item else { return }
            let move = CGSize(width: grip.move.width / page.scale, height: grip.move.height / page.scale), paper = page.pageSize
            switch grip.part {
            case .corner(let corner):
                item.now = item.start.resized(corner, by: move, on: paper).fitted()
                // Words can need another height than the finger wants: the lower
                // edge stays where it is.
                if corner.isTop, item.now.text != nil { item.now.rect.origin.y = max(item.start.rect.maxY - item.now.rect.height, 0) }
            case .both: item.now = item.start.scaled(by: grip.factor, moved: move, on: paper)
            case .whole, nil: item.now = item.start.moved(by: move, on: paper)
            }
            guard item.now != self.item?.now else { return }
            self.item = item
            let isDrawnAgain = if case .corner = grip.part { item.now.text != nil } else { false }
            page.show(held: item.now, from: item.old, isDrawnAgain: isDrawnAgain)
            page.carry(item.now.way(from: item.old))
        }
    }

    private func end(isDone: Bool, _ grip: Grip?) {
        link?.invalidate()
        link = nil
        guard let held, let page else { return }
        self.held = nil
        switch held {
        case .box:
            // Then nobody has to be told how it works.
            if isDone, grip?.hasMoved == true { UserDefaults.standard.set(true, forKey: MapPenModel.Keys.hands) }
            map?.end(isDropped: isDone)
            map?.endSizing(isDone: isDone)
        case .item(let id):
            guard let item else { break }
            self.item = nil
            let isMoved = isDone && item.now != item.old
            // Writing can have become type meanwhile, so what lies on it is
            // looked up again.
            if isMoved, model.item(id) != nil { model.change(item.now, with: model.load(on: item.old)) }
            page.letGo(id, model.item(id) ?? item.old)
            // Held without a move: someone wants to do something with it.
            if isDone, !isMoved, !item.wasChosen { page.showItemMenu() }
        }
        page.putDown()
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
        guard let place = grip.grip?.place, let seen = page.seen, grip.grip?.part == .whole else { return }
        let by = Self.speed(at: place, in: seen)
        // The paper moves below the finger, so the thing goes on with it.
        if by != .zero, page.onScroll?(by) != .zero { grip.update() }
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
        return !(touch.view is UIControl) && !page.isTyping(at: touch) && !MapView.isPalm(touch)
    }

    /// Scrolling and zooming wait until it is clear that nothing is held. So
    /// does a finger that draws.
    func gestureRecognizer(_: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        if other === page?.canvas.drawingGestureRecognizer { return model.tools.allowsFinger }
        return other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer
    }
}
