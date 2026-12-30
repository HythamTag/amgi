//
//  MapPartHands.swift
//  SubjectsFeature
//

import AppCore
import Handwriting
import Theme
import UIKit

/// Where a part of a box goes when the finger lets go.
enum MapPartDrop: Equatable, Sendable {
    /// In its own box, with so many of the others before it.
    case place(Int)
    /// Below everything in another box.
    case onto(UUID)
    /// It becomes a box. The point is its upper left corner on the map.
    case out(CGPoint)
}

/// The small grips at the parts of the chosen box: up and down changes their
/// order, and away from the box a part becomes a box, or goes into another one.
@MainActor
final class MapPartHands {
    struct Ground: Equatable {
        var id: UUID
        /// On the paper.
        var rect: CGRect
        var drawing: MapBoxDrawing
        var scale: CGFloat
        /// The grips are where the branch comes in, away from the buttons.
        var isOnRight: Bool
    }

    /// Closer to each other, a finger would take the wrong one.
    private static let least: CGFloat = 20
    /// Around the box this still means its own box, on the screen.
    private static let around = CGSize(width: 44, height: 28)

    private let map: MapModel
    private let controls: UIView
    private var ground: Ground?
    private var grips: [UUID: MapPartGrip] = [:]
    private let mark = UIView()
    private var drag: Drag?
    /// How a part looks, on the screen.
    var picture: (_ box: UUID, _ place: CGRect) -> UIImage? = { _, _ in nil }
    /// Of a box, below what is lifted.
    var colour = UIColor.white { didSet { grips.values.forEach { $0.backgroundColor = colour } } }
    var onBegin: () -> Void = {}
    var onEnd: () -> Void = {}

    private struct Drag {
        let part: UUID
        let start: CGPoint
        let view: UIView
        /// Of the part when it was lifted.
        let from: CGRect
        var drop: MapPartDrop?
    }

    var isDragging: Bool { drag != nil }

    init(map: MapModel, controls: UIView) {
        self.map = map
        self.controls = controls
        mark.isHidden = true
        mark.isUserInteractionEnabled = false
        controls.addSubview(mark)
    }

    // MARK: Showing

    func show(_ new: Ground?) {
        guard drag == nil else { return }
        ground = new
        let places = new.map(places) ?? []
        for (id, grip) in grips where !places.contains(where: { $0.id == id }) {
            grip.removeFromSuperview()
            grips[id] = nil
        }
        guard let new else { return }
        for (id, area) in places {
            let grip = grips[id] ?? make(id)
            grips[id] = grip
            grip.center = CGPoint(x: new.isOnRight ? area.maxX + 6 : area.minX - 6, y: area.midY)
        }
    }

    /// Each part on the screen, or none when there is nothing to change.
    private func places(_ ground: Ground) -> [(id: UUID, area: CGRect)] {
        guard let box = map.map[ground.id], box.parts.count > 1 || !box.title.isEmpty else { return [] }
        let all = box.parts.compactMap { part in ground.drawing.place(of: part.id).map { (id: part.id, area: onScreen($0, ground)) } }
        for (one, next) in zip(all, all.dropFirst()) where next.area.midY - one.area.midY < Self.least { return [] }
        return all
    }

    /// As wide as the box, at the height of the part.
    private func onScreen(_ place: CGRect, _ ground: Ground) -> CGRect {
        let scale = ground.scale
        return CGRect(x: ground.rect.minX * scale, y: (ground.rect.minY + place.minY) * scale, width: ground.rect.width * scale, height: place.height * scale)
    }

    private func make(_ part: UUID) -> MapPartGrip {
        let grip = MapPartGrip()
        grip.backgroundColor = colour
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pulled(_:)))
        // At once, or the map would scroll.
        press.minimumPressDuration = 0
        press.allowableMovement = .greatestFiniteMagnitude
        grip.addGestureRecognizer(press)
        grip.part = part
        grip.accessibilityIdentifier = "map.part"
        grip.accessibilityLabel = L("Move this part")
        grip.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: L("Move Up")) { [weak self] _ in self?.step(part, -1) ?? false },
            UIAccessibilityCustomAction(name: L("Move Down")) { [weak self] _ in self?.step(part, 1) ?? false },
        ]
        controls.addSubview(grip)
        return grip
    }

    private func step(_ part: UUID, _ way: Int) -> Bool {
        guard let ground, let parts = map.map[ground.id]?.parts, let number = parts.firstIndex(where: { $0.id == part }), parts.indices.contains(number + way) else { return false }
        map.movePart(part, of: ground.id, to: .place(number + way))
        return true
    }

    // MARK: Moving

    @objc private func pulled(_ press: UILongPressGestureRecognizer) {
        let point = press.location(in: controls)
        switch press.state {
        case .began: if let grip = press.view as? MapPartGrip, let part = grip.part { begin(part, at: point) }
        case .changed: move(to: point)
        case .ended: end(isDropped: true)
        case .cancelled, .failed: end(isDropped: false)
        default: break
        }
    }

    private func begin(_ part: UUID, at point: CGPoint) {
        guard drag == nil, let ground, let place = ground.drawing.place(of: part) else { return }
        let area = onScreen(place, ground), view = UIImageView(image: picture(ground.id, place))
        view.frame = area
        view.backgroundColor = colour
        view.layer.cornerRadius = 10
        view.layer.borderWidth = 1.5
        view.layer.borderColor = controls.tintColor.cgColor
        view.clipsToBounds = true
        view.alpha = 0.92
        controls.addSubview(view)
        drag = Drag(part: part, start: point, view: view, from: area)
        for (id, grip) in grips where id != part { grip.isHidden = true }
        if let grip = grips[part] { controls.bringSubviewToFront(grip) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onBegin()
        move(to: point)
    }

    private func move(to point: CGPoint) {
        guard var drag, let ground, let box = map.map[ground.id] else { return }
        let area = drag.from.offsetBy(dx: point.x - drag.start.x, dy: point.y - drag.start.y)
        drag.view.frame = area
        grips[drag.part]?.center = CGPoint(x: ground.isOnRight ? area.maxX + 6 : area.minX - 6, y: area.midY)
        let new = Self.drop(of: drag.part, at: point, corner: area.origin, box: box, ground: ground, plan: map.plan)
        if new != drag.drop, let old = drag.drop, !old.isSameKind(as: new) { UISelectionFeedbackGenerator().selectionChanged() }
        drag.drop = new
        self.drag = drag
        show(mark: new, drag, ground, box)
    }

    /// - Parameters:
    ///   - point: of the finger, on the screen.
    ///   - corner: of the lifted part, on the screen.
    static func drop(of part: UUID, at point: CGPoint, corner: CGPoint, box: MapBox, ground: Ground, plan: MapPlan) -> MapPartDrop {
        let scale = max(ground.scale, 0.01), rect = ground.rect
        let own = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
        if own.insetBy(dx: -around.width, dy: -around.height).contains(point) {
            let place = box.parts.count { one in
                guard one.id != part, let area = ground.drawing.place(of: one.id) else { return false }
                return (rect.minY + area.midY) * scale < point.y
            }
            return .place(place)
        }
        if let other = plan.box(at: CGPoint(x: point.x / scale, y: point.y / scale)), other != ground.id { return .onto(other) }
        return .out(CGPoint(x: corner.x / scale, y: corner.y / scale))
    }

    /// A line between two parts, or a frame around another box.
    private func show(mark drop: MapPartDrop, _ drag: Drag, _ ground: Ground, _ box: MapBox) {
        mark.isHidden = false
        controls.bringSubviewToFront(mark)
        let scale = ground.scale
        switch drop {
        case .place(let place):
            let others = box.parts.filter { $0.id != drag.part }.compactMap { ground.drawing.place(of: $0.id) }.map { onScreen($0, ground) }
            let y = others.indices.contains(place) ? others[place].minY - 2 : (others.last?.maxY ?? drag.from.minY) + 2
            mark.backgroundColor = controls.tintColor
            mark.layer.borderWidth = 0
            mark.layer.cornerRadius = 2
            mark.frame = CGRect(x: ground.rect.minX * scale + 6, y: y - 2, width: max(ground.rect.width * scale - 12, 4), height: 4)
        case .onto(let id):
            guard let rect = map.plan.rects[id] else { return mark.isHidden = true }
            mark.backgroundColor = .clear
            mark.layer.borderColor = controls.tintColor.cgColor
            mark.layer.borderWidth = 3
            mark.layer.cornerRadius = MapBoxDrawing.corner * scale + 5
            mark.frame = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).insetBy(dx: -5, dy: -5)
        case .out: mark.isHidden = true
        }
    }

    private func end(isDropped: Bool) {
        guard let drag else { return }
        self.drag = nil
        mark.isHidden = true
        drag.view.removeFromSuperview()
        for grip in grips.values { grip.isHidden = false }
        if isDropped, let ground, let drop = drag.drop { map.movePart(drag.part, of: ground.id, to: drop) }
        onEnd()
    }
}

private extension MapPartDrop {
    func isSameKind(as other: MapPartDrop) -> Bool {
        switch (self, other) {
        case (.place(let one), .place(let two)): one == two
        case (.onto(let one), .onto(let two)): one == two
        case (.out, .out): true
        default: false
        }
    }
}

/// Three lines, as everywhere where something can be moved. Whatever touches
/// it, a finger or the pencil, moves the part.
final class MapPartGrip: UIControl {
    var part: UUID?
    private let sign = UIImageView(image: UIImage(systemName: "line.3.horizontal", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))

    override init(frame: CGRect = .zero) {
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 20))
        layer.cornerRadius = 10
        layer.borderWidth = 1
        sign.center = CGPoint(x: 14, y: 10)
        sign.contentMode = .center
        addSubview(sign)
        isAccessibilityElement = true
        accessibilityTraits = .button
        tintColorDidChange()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        sign.frame = bounds
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        layer.borderColor = tintColor.cgColor
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: -2, dy: -4).contains(point) }
}

extension MapModel {
    /// Everything that is written on the box comes along as a part, or it would
    /// stay behind while the others move.
    func movePart(_ part: UUID, of id: UUID, to drop: MapPartDrop) {
        guard !isFixed, !isRead, test == nil, let box = map[id], let number = box.parts.firstIndex(where: { $0.id == part }) else { return }
        let one = box.parts[number]
        LastSteps.note("moved a part of a box")
        switch drop {
        case .place(let place):
            guard place != number else { return }
            let ink = pen.takeIn(id)
            change(ink: ink?.left) { $0.change(id) { box in
                box.parts.remove(at: number)
                box.parts.insert(one, at: min(max(place, 0), box.parts.count))
                if let new = ink?.part { box.parts.append(new) }
            } }
            pen.fit(id, on: self)
        case .onto(let other):
            guard let goal = map[other], other != id else { return }
            let ink = pen.takeIn(id), there = pen.takeIn(other), isClosed = map.isClosed(goal)
            change(ink: { strokes in
                let left = ink?.left(strokes) ?? strokes
                return there?.left(left) ?? left
            }) { map in
                map.change(id) { box in
                    box.parts.remove(at: number)
                    if let new = ink?.part { box.parts.append(new) }
                }
                map.change(other) { box in
                    if isClosed { box.isClosed = false }
                    if let new = there?.part { box.parts.append(new) }
                    box.parts.append(one)
                }
            }
            for one in [id, other] { pen.fit(one, on: self) }
        case .out(let corner):
            let ink = pen.takeIn(id)
            var new = MapBox(title: "")
            new.parts = [one]
            change(ink: ink?.left) { map in
                map.change(id) { box in
                    box.parts.remove(at: number)
                    if let new = ink?.part { box.parts.append(new) }
                }
                // A tidy map has its own place for everything.
                if map.isTidy { _ = map.add(new, under: id) } else { map.add(new, from: corner) }
            }
            chosen = [new.id]
            pen.fit(id, on: self)
        }
    }
}
