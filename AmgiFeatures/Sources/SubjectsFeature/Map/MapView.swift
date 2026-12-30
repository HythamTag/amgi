//
//  MapView.swift
//  SubjectsFeature
//

import AppShared
import Handwriting
import PencilKit
import Theme
import UIKit

/// What the page shows of its map.
struct MapShown: Equatable {
    var plan: MapPlan
    var ink: MapInk
    var boxes: [UUID: MapBoxDrawing]
    var lines: [MapLine]
    /// What the lines say, a branch by the box it leads to.
    var words: [UUID: String]
    /// How many boxes are out of sight below a folded one.
    var hidden: [UUID: Int]
    var chosen: Set<UUID>
    var naming: MapModel.Naming?
    var bright: Set<UUID>?
    var connecting: UUID?
    var isTest: Bool
    /// Only to look at, such as beside a card.
    var isFixed: Bool
    var isRead: Bool
    /// What someone wrote in them is being read.
    var reading: Set<UUID>
}

extension MapModel {
    var shown: MapShown {
        let map = map
        var words: [UUID: String] = [:]
        for line in map.lines { words[line.id] = line.words }
        for box in map.boxes { if let name = box.lineWords { words[box.id] = name } }
        if let test { words = Dictionary(uniqueKeysWithValues: words.map { ($0, test.words(of: $0, $1)) }) }
        return MapShown(
            plan: plan, ink: artist.ink, boxes: artist.boxes, lines: map.look.showsLines ? map.lines : [], words: words,
            hidden: Dictionary(uniqueKeysWithValues: map.boxes.filter(\.isFolded).map { ($0.id, map.hidden(below: $0.id)) }),
            chosen: chosen, naming: style == .map ? naming : nil, bright: bright, connecting: connecting, isTest: test != nil,
            isFixed: isFixed || style != .map, isRead: isRead, reading: pen.reading
        )
    }
}

/// The boxes and lines of a map on a page, below the ink. The pencil draws and
/// writes over them. A finger taps and moves them, without any mode for it.
final class MapView: UIView, UITextFieldDelegate, TakesNoLetters {
    private let model: DocumentModel
    private let map: MapModel
    private weak var canvas: PKCanvasView?
    private var shown: MapShown?
    private var scale: CGFloat = 0
    private var visible: CGRect?
    private var boxes: [UUID: MapBoxView] = [:]
    private var branches: [UUID: CAShapeLayer] = [:]
    private var frames: [UUID: CAShapeLayer] = [:]
    private var curves: [UUID: (line: CAShapeLayer, arrows: CAShapeLayer, words: MapLineWords)] = [:]
    private var words: [UUID: MapLineWords] = [:]
    private var folds: [UUID: MapRoundButton] = [:]
    private var waiting: [UUID: UIActivityIndicatorView] = [:]
    private let rules = CAShapeLayer()
    private let lines = UIView()
    /// Its small buttons and the field for a name. They lie above the ink, or
    /// nobody could touch them.
    let controls = MapControls()
    private let addChild = MapRoundButton()
    private let addNeighbour = MapRoundButton()
    private let mark = UIView()
    /// What the line under the pen would do.
    private let hint = CAShapeLayer()
    /// Where the box under the finger lines up with others.
    private let guides = CAShapeLayer()
    /// The pencil is close above it.
    private var hovered: UUID?
    private lazy var field = makeField()
    private var fieldBox: UUID?
    private var drag: Drag?
    private var sizing: Sizing?
    /// Around the only chosen box, with the points that change its size.
    private let sizeFrame = SizeFrame(line: 1, corner: 10)
    /// At the parts of the only chosen box.
    private lazy var parts = MapPartHands(map: map, controls: controls)
    private lazy var menu = BesideMenu(for: self) { [weak self] in self?.menuArea } elements: { [weak self] in
        guard let self, !map.chosen.isEmpty else { return [] }
        return MapMenu(map: map, model: model).elements
    }

    private struct Drag {
        /// Under the finger.
        var lead: UUID
        var ids: Set<UUID>
        /// With everything below them.
        var all: Set<UUID>
        var start: CGPoint
        var now: CGPoint
        var drop: MapDrop?
        var guides: MapGuides?
    }

    /// A box between two fingers, or at one of its points.
    private struct Sizing {
        var id: UUID
        /// On the paper, as it was before.
        var start: CGRect
        /// What is written in it needs this much.
        var least: CGSize
        /// This point of it stays where it is.
        var anchor: CGPoint
        var room: CGSize
        var rect: CGRect
        var drawing: MapBoxDrawing
    }

    init(model: DocumentModel, map: MapModel, canvas: PKCanvasView? = nil) {
        self.model = model
        self.map = map
        self.canvas = canvas
        super.init(frame: .zero)
        inputAssistantItem.leadingBarButtonGroups = []
        inputAssistantItem.trailingBarButtonGroups = []
        accessibilityIdentifier = "map"
        lines.isUserInteractionEnabled = false
        lines.layer.addSublayer(rules)
        rules.fillColor = nil
        rules.lineWidth = 1
        addSubview(lines)
        mark.isUserInteractionEnabled = false
        mark.isHidden = true
        addSubview(mark)
        hint.zPosition = -1
        controls.layer.addSublayer(hint)
        guides.fillColor = nil
        guides.lineWidth = 1
        controls.layer.addSublayer(guides)
        for (button, name, key) in [(addChild, L("New Box Below"), "map.addChild"), (addNeighbour, L("New Box Beside"), "map.addNeighbour")] {
            button.accessibilityLabel = name
            button.accessibilityIdentifier = key
            button.isHidden = true
            button.reach = 44
            controls.addSubview(button)
        }
        addChild.addAction(UIAction { [weak self] _ in self?.map.addChild() }, for: .touchUpInside)
        addNeighbour.addAction(UIAction { [weak self] _ in
            if let id = self?.map.one?.id { self?.map.addNeighbour(of: id) }
        }, for: .touchUpInside)
        sizeFrame.isHidden = true
        controls.addSubview(sizeFrame)
        map.pen.onTap = { [weak self] in self?.tapped(on: $0, isPen: true) }
        map.pen.onHint = { [weak self] in self?.show(hint: $0) }
        map.onMenu = { [weak self] in self?.menu.show() }
        parts.picture = { [weak self] in self?.boxes[$0]?.picture(of: $1) }
        parts.onBegin = { [weak self] in
            self?.menu.hide()
            for button in [self?.addChild, self?.addNeighbour, self?.sizeFrame] { button?.isHidden = true }
        }
        parts.onEnd = { [weak self] in if let self, let shown { showHandles(shown) } }
    }

    /// The side of a hand is larger than a finger.
    static func isPalm(_ touch: UITouch) -> Bool { touch.isPalm }

    static let hands = [UITouch.TouchType.direct, .indirect, .indirectPointer].map { NSNumber(value: $0.rawValue) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        if let shown { show(shown) }
    }

    // MARK: Showing

    /// Light or dark, as the paper. The boxes bring their own colours.
    private func colour(_ ink: MapInk) {
        rules.strokeColor = ink.rule.cgColor
        sizeFrame.fill(ink.ground)
        parts.colour = ink.ground
        waiting.values.forEach { $0.color = ink.small }
        field.backgroundColor = ink.ground
        field.textColor = ink.words
        field.overrideUserInterfaceStyle = ink.isNight ? .dark : .light
    }

    func show(_ new: MapShown) {
        let old = shown
        shown = new
        controls.isUserInteractionEnabled = !new.isFixed
        if new.isRead, isFirstResponder {
            // The keyboard moves after the update. In the middle of it the
            // whole app can stop.
            Task { [weak self] in if let self, shown?.isRead == true { resignFirstResponder() } }
        }
        if old?.chosen.isEmpty == false, new.chosen.isEmpty || new.naming != nil || new.connecting != nil { menu.hide() }
        if old?.ink != new.ink { colour(new.ink) }
        guard scale > 0 else { return }
        defer { menu.follow() }
        // A box that someone just changed is there at once. A whole map, or a
        // new size of all boxes, would keep the fingers waiting.
        let isSmall = old.map { old in new.boxes.count { old.boxes[$0.key] != $0.value } < 4 } == true
        for (id, view) in boxes where new.plan.rects[id] == nil {
            view.removeFromSuperview()
            boxes[id] = nil
        }
        // Only a change moves the boxes softly. A zoom puts them in place.
        let isSoft = old != nil && old?.plan != new.plan && window != nil && !UIAccessibility.isReduceMotionEnabled
        var fresh: Set<UUID> = []
        for (id, drawing) in new.boxes {
            guard let rect = new.plan.rects[id] else { continue }
            var view = boxes[id]
            if view == nil {
                let made = MapBoxView(id: id, folder: model.folder.url)
                insertSubview(made, belowSubview: mark)
                made.place(in: rect, scale: scale)
                boxes[id] = made
                fresh.insert(id)
                view = made
            }
            view?.setChosen(new.chosen.contains(id) || new.connecting == id, accent: tintColor)
            view?.setHovered(hovered == id, accent: tintColor)
            view?.alpha = new.bright?.contains(id) == false ? 0.2 : 1
            if view.map(isFar) != true, sizing?.id != id { view?.show(drawing, scale: scale, atOnce: isSmall) }
        }
        let move = { [self] in
            for (id, view) in boxes { if let rect = new.plan.rects[id], sizing?.id != id { view.place(in: rect, scale: scale) } }
        }
        if isSoft, drag == nil {
            for id in fresh { boxes[id]?.alpha = 0 }
            UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) { [self] in
                move()
                for id in fresh { boxes[id]?.alpha = new.bright?.contains(id) == false ? 0.2 : 1 }
            }
        } else {
            move()
        }
        showLines(new, isSoft: isSoft)
        showFolds(new)
        showWaiting(new)
        showHandles(new)
        showField(new)
        hideFar()
    }

    /// The box that the pencil is above lights up: what someone writes now is
    /// for it.
    func hover(at place: CGPoint?) {
        let new = place.flatMap { place in
            shown.flatMap { $0.isFixed || $0.isRead || $0.isTest || scale <= 0 ? nil : $0.plan.box(at: onPaper(place)) }
        }
        guard new != hovered else { return }
        for (id, isOn) in [(hovered, false), (new, true)] { if let id { boxes[id]?.setHovered(isOn, accent: tintColor) } }
        hovered = new
    }

    func place(scale: CGFloat) {
        guard scale != self.scale || frame != superview?.bounds else { return }
        if let bounds = superview?.bounds { frame = bounds }
        lines.frame = bounds
        controls.frame = frame
        self.scale = scale
        map.pen.scale = scale
        if let shown { show(shown) }
    }

    /// `visible` is the screen in the coordinates of the page.
    func show(visible: CGRect) {
        self.visible = visible
        hideFar()
    }

    private func isFar(_ view: UIView) -> Bool {
        guard let visible else { return false }
        return !visible.insetBy(dx: -visible.width / 2, dy: -visible.height / 2).intersects(view.frame)
    }

    /// What is far out of sight is not drawn.
    private func hideFar() {
        for (id, view) in boxes {
            let isFar = isFar(view)
            if view.isHidden != isFar { view.isHidden = isFar }
            if !isFar, sizing?.id != id, let drawing = shown?.boxes[id] { view.show(drawing, scale: scale, atOnce: false) }
        }
    }

    private func onScreen(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }

    private func onPaper(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x / scale, y: point.y / scale) }

    private func onScreen(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale)
    }

    /// The boxes that a line would reach or a loop would choose, or the place of
    /// a new one.
    private func show(hint new: MapPen.Hint?) {
        let path = CGMutablePath()
        func add(_ rect: CGRect, room: CGFloat) {
            path.addPath(UIBezierPath(roundedRect: onScreen(rect).insetBy(dx: -room, dy: -room), cornerRadius: MapBoxDrawing.corner * scale + room).cgPath)
        }
        switch new {
        case .boxes(let ids): for id in ids { if let rect = shown?.plan.rects[id] { add(rect, room: 4) } }
        case .newBox(let rect): add(rect, room: 0)
        case nil: break
        }
        let isNew = if case .newBox? = new { true } else { false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hint.path = path
        hint.strokeColor = tintColor.withAlphaComponent(isNew ? 0.5 : 0.9).cgColor
        hint.fillColor = tintColor.withAlphaComponent(isNew ? 0.05 : 0).cgColor
        hint.lineWidth = isNew ? 1.5 : 3
        hint.lineDashPattern = isNew ? [7, 5] : nil
        CATransaction.commit()
    }

    // MARK: Lines

    private func showLines(_ new: MapShown, isSoft: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let size = CGAffineTransform(scaleX: scale, y: scale)
        func scaled(_ path: CGPath) -> CGPath {
            let new = CGMutablePath()
            new.addPath(path, transform: size)
            return new
        }
        func pale(_ id: UUID) -> Float { new.bright?.contains(id) == false ? 0.2 : 1 }

        let children = Set(new.plan.branches.map(\.child))
        for (id, layer) in branches where !children.contains(id) {
            layer.removeFromSuperlayer()
            branches[id] = nil
        }
        for (place, branch) in new.plan.branches.enumerated() {
            let id = branch.child
            let layer = branches[id] ?? CAShapeLayer()
            let path = scaled(MapArtist.path(branch.points))
            if branches[id] == nil {
                layer.fillColor = nil
                layer.lineCap = .round
                lines.layer.addSublayer(layer)
                branches[id] = layer
            } else if isSoft, let old = layer.path {
                let move = CABasicAnimation(keyPath: "path")
                move.fromValue = old
                move.toValue = path
                move.duration = 0.25
                move.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(move, forKey: "path")
            }
            layer.path = path
            layer.zPosition = CGFloat(place)
            layer.lineWidth = max(MapArtist.lineWidth * scale, 1)
            layer.strokeColor = new.ink.line(new.boxes[id]?.look.tint ?? .blue).cgColor
            layer.opacity = pale(id)
            layer.isHidden = drag?.ids.contains(id) == true
        }

        for (id, layer) in frames where new.plan.frames[id] == nil {
            layer.removeFromSuperlayer()
            frames[id] = nil
        }
        for (id, frame) in new.plan.frames {
            let layer = frames[id] ?? CAShapeLayer()
            if frames[id] == nil {
                layer.zPosition = -1
                lines.layer.addSublayer(layer)
                frames[id] = layer
            }
            let color = new.ink.line(new.boxes[id]?.look.tint ?? .blue)
            layer.path = UIBezierPath(roundedRect: onScreen(frame), cornerRadius: MapArtist.frameCorner * scale).cgPath
            layer.fillColor = color.withAlphaComponent(0.07).cgColor
            layer.strokeColor = color.cgColor
            layer.lineWidth = 1.5
            layer.opacity = pale(id)
        }

        let table = CGMutablePath()
        for rule in new.plan.rules { table.addLines(between: rule.map(onScreen)) }
        rules.path = table
        showCurves(new, scaled: scaled)
        showWords(new)
    }

    /// The words of the branches.
    private func showWords(_ new: MapShown) {
        for (id, old) in words where new.plan.words[id] == nil {
            old.removeFromSuperview()
            words[id] = nil
        }
        for (id, place) in new.plan.words {
            guard let text = new.words[id] else { continue }
            let label = words[id] ?? newWords(id)
            words[id] = label
            label.show(text, edge: new.ink.line(new.boxes[id]?.look.tint ?? .blue), at: onScreen(place), scale: scale, ink: new.ink)
            label.accessibilityLabel = L("Line from \(map.map[id]?.parent.map(name) ?? "") to \(name(id)): \(text)")
            label.alpha = new.bright?.contains(id) == false ? 0.2 : 1
            label.isHidden = drag?.ids.contains(id) == true
        }
    }

    private func newWords(_ id: UUID) -> MapLineWords {
        let label = MapLineWords()
        label.onOpen = { [weak self] in self?.open(line: id) }
        controls.insertSubview(label, at: 0)
        return label
    }

    /// The line whose words are at a point of the paper. They are small, so
    /// right beside them counts where nothing else is.
    private func line(at point: CGPoint, isOnBox: Bool) -> UUID? {
        guard shown?.isFixed == false, !map.isChoosing, shown?.connecting == nil else { return nil }
        let place = onScreen(point), all = words.merging(curves.mapValues(\.words)) { words, _ in words }.filter { !$0.value.isHidden }
        func isCloser(_ one: UIView, _ other: UIView) -> Bool { MapPen.distance(one.center, place) < MapPen.distance(other.center, place) }
        if let hit = all.filter({ $0.value.frame.contains(place) }).min(by: { isCloser($0.value, $1.value) }) { return hit.key }
        guard !isOnBox else { return nil }
        return all.filter { MapPen.distance($0.value.frame, place) <= 12 }.min { isCloser($0.value, $1.value) }?.key
    }

    private func open(line id: UUID) {
        if shown?.isTest == true { return map.changeTest { $0.open(line: id) } }
        map.endNaming()
        map.line = id
    }

    private func showCurves(_ new: MapShown, scaled: (CGPath) -> CGPath) {
        let all = new.lines.compactMap { line in new.plan.curves[line.id].map { (line, $0) } }
        let ids = Set(all.map(\.0.id))
        for (id, old) in curves where !ids.contains(id) {
            old.line.removeFromSuperlayer()
            old.arrows.removeFromSuperlayer()
            old.words.removeFromSuperview()
            curves[id] = nil
        }
        for (line, curve) in all {
            let one = curves[line.id] ?? newCurve(line.id)
            let isPale = new.bright.map { !$0.contains(line.from) || !$0.contains(line.to) } == true
            for layer in [one.line, one.arrows] {
                layer.strokeColor = new.ink.grey.cgColor
                layer.lineWidth = max(2 * scale, 1)
                layer.opacity = isPale ? 0.2 : 1
            }
            one.line.lineDashPattern = [7, 6].map { NSNumber(value: Double(max($0 * scale, 3))) }
            one.line.path = scaled(MapArtist.path(curve))
            one.arrows.path = scaled(MapArtist.arrows(curve, line.arrow))
            one.words.alpha = isPale ? 0.2 : 1
            // A line without words still has a place to touch.
            let middle = onScreen(curve.middle)
            let text = new.words[line.id] ?? ""
            one.words.show(
                text.isEmpty ? "…" : text, edge: new.ink.grey.withAlphaComponent(0.4), at: CGRect(origin: middle, size: .zero), scale: scale, ink: new.ink
            )
            one.words.accessibilityLabel = L("Line from \(name(line.from)) to \(name(line.to)): \(text)")
        }
    }

    private func newCurve(_ id: UUID) -> (line: CAShapeLayer, arrows: CAShapeLayer, words: MapLineWords) {
        let one = (line: CAShapeLayer(), arrows: CAShapeLayer(), words: newWords(id))
        for layer in [one.line, one.arrows] {
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.zPosition = 100_000
            lines.layer.addSublayer(layer)
        }
        curves[id] = one
        return one
    }

    // MARK: Buttons

    private func showFolds(_ new: MapShown) {
        for (id, button) in folds where new.plan.folds[id] == nil {
            button.removeFromSuperview()
            folds[id] = nil
        }
        for (id, place) in new.plan.folds {
            let button = folds[id] ?? MapRoundButton()
            if folds[id] == nil {
                button.addAction(UIAction { [weak self] _ in self?.map.toggleFold(id) }, for: .touchUpInside)
                button.accessibilityIdentifier = "map.fold"
                controls.addSubview(button)
                folds[id] = button
            }
            let count = new.hidden[id], height = 26 * scale
            button.show(
                count.map { $0.formatted() }, symbol: count == nil ? "minus" : nil,
                color: new.ink.line(new.boxes[id]?.look.tint ?? .blue), isFilled: false, height: height, ink: new.ink
            )
            let name = name(id)
            button.accessibilityLabel = count == nil ? L("Fold \(name)") : L("Unfold \(name)")
            let width = count == nil ? height : max(button.sizeThatFits(CGSize(width: 400, height: height)).width, height)
            let center = onScreen(place)
            button.frame = CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
            button.alpha = new.bright?.contains(id) == false ? 0.2 : 1
            button.isHidden = drag?.all.contains(id) == true
        }
    }

    /// In the bar with the name, until the writing is type.
    private func showWaiting(_ new: MapShown) {
        for (id, view) in waiting where !new.reading.contains(id) || new.plan.rects[id] == nil {
            view.removeFromSuperview()
            waiting[id] = nil
        }
        for id in new.reading {
            guard let rect = new.plan.rects[id], let drawing = new.boxes[id] else { continue }
            let view = waiting[id] ?? UIActivityIndicatorView(style: .medium)
            if waiting[id] == nil {
                view.color = new.ink.small
                view.accessibilityLabel = L("Reading…")
                view.isUserInteractionEnabled = false
                controls.addSubview(view)
                view.startAnimating()
                waiting[id] = view
            }
            let area = onScreen(rect)
            view.center = CGPoint(x: area.maxX - 20, y: area.minY + min((drawing.name > 0 ? drawing.name : 44) * scale, 44) / 2)
        }
    }

    /// Between a box and the line with its points. The small grips at its parts
    /// need the room, and so does the button that folds.
    private static let around: CGFloat = 10

    private static func sizes(around box: CGRect) -> CGRect { SizePoint.frame(around: box.insetBy(dx: -around, dy: -around)) }

    /// A box that is tiny on the screen has no room for the points.
    private func canSize(_ id: UUID, _ shown: MapShown) -> Bool {
        guard shown.chosen == [id], !map.isChoosing, !shown.isRead, let rect = shown.plan.rects[id] else { return false }
        return rect.width * scale > 40 && rect.height * scale > 20
    }

    /// Around the only chosen box: the points that change its size, and "+",
    /// one for a box below it and one for a box beside it.
    private func showHandles(_ new: MapShown) {
        let one = new.chosen.count == 1 ? new.chosen.first : nil
        let isOn = one != nil && new.naming == nil && !new.isTest && !new.isFixed && new.connecting == nil && drag == nil && !map.isChoosing
        guard isOn, let one, let rect = new.plan.rects[one], let head = new.boxes[one]?.size.head else {
            addChild.isHidden = true
            addNeighbour.isHidden = true
            sizeFrame.isHidden = true
            parts.show(nil)
            return
        }
        let area = onScreen(sizing?.rect ?? rect), hasPoints = canSize(one, new), outer = hasPoints ? Self.sizes(around: area) : area
        sizeFrame.isHidden = !hasPoints
        sizeFrame.frame = outer
        guard sizing == nil else {
            addChild.isHidden = true
            addNeighbour.isHidden = true
            parts.show(nil)
            return
        }
        if let drawing = new.boxes[one] {
            parts.show(MapPartHands.Ground(id: one, rect: rect, drawing: drawing, scale: scale, isOnRight: isLeft(one, new)))
        }
        let away: CGFloat = hasPoints ? SizeFrame.point / 2 + 4 : 6
        let fold = push(foldOf: one, new, area, outer, away: away)
        let side = min(max(28 * scale, 24), 34), isMiddle = new.boxes[one]?.look.isMiddle == true, isLeft = isLeft(one, new)
        // Below the button that folds, when there is one.
        var child = CGPoint(x: isLeft ? outer.minX - away - side / 2 : outer.maxX + away + side / 2, y: area.minY + min(head, rect.height) / 2 * scale)
        if let fold, abs(fold.x - child.x) < side + 8, abs(fold.y - child.y) < side + 8 { child.y += 13 * scale + side }
        var neighbour = CGPoint(x: area.midX, y: outer.maxY + away + side / 2)
        if let fold, abs(fold.x - neighbour.x) < side, abs(fold.y - neighbour.y) < side + 8 { neighbour.x += 13 * scale + side }
        for (button, center) in [(addChild, child), (addNeighbour, neighbour)] {
            button.show(nil, symbol: "plus", color: tintColor, isFilled: true, height: side)
            button.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            button.center = center
            button.isHidden = false
            controls.bringSubviewToFront(button)
        }
        if isMiddle { addNeighbour.isHidden = true }
    }

    /// The button that folds makes way for the points as long as they are
    /// there.
    /// - Returns: where it is now.
    private func push(foldOf id: UUID, _ new: MapShown, _ area: CGRect, _ outer: CGRect, away: CGFloat) -> CGPoint? {
        guard let place = new.plan.folds[id], let button = folds[id] else { return nil }
        var center = onScreen(place)
        let half = CGSize(width: button.bounds.width / 2 + away, height: button.bounds.height / 2 + away)
        if center.x > area.maxX {
            center.x = max(center.x, outer.maxX + half.width)
        } else if center.x < area.minX {
            center.x = min(center.x, outer.minX - half.width)
        } else if center.y > area.maxY {
            center.y = max(center.y, outer.maxY + half.height)
        }
        button.center = center
        return center
    }

    // MARK: Menu

    /// The chosen boxes, as far as they are in sight. The "+" below one of them
    /// stays free.
    private var menuArea: CGRect? {
        guard scale > 0, let area = map.chosenArea.map(onScreen) else { return nil }
        let seen = visible.map(area.intersection) ?? area
        return seen.isNull ? nil : CGRect(x: seen.minX, y: seen.minY, width: seen.width, height: seen.height + 44)
    }

    override func willMove(toWindow new: UIWindow?) {
        super.willMove(toWindow: new)
        if new == nil { menu.hide() }
    }

    // MARK: Names

    private func showField(_ new: MapShown) {
        guard let naming = new.naming, let rect = new.plan.rects[naming.box], let drawing = new.boxes[naming.box] else {
            guard fieldBox != nil else { return }
            fieldBox = nil
            field.isInUse = false
            field.isHidden = true
            let goesOn = !new.isTest && !new.chosen.isEmpty
            // The keyboard moves after the update. In the middle of it the
            // whole app can stop.
            Task { [weak self] in
                guard let self, fieldBox == nil else { return }
                field.resignFirstResponder()
                if goesOn, window != nil { becomeFirstResponder() }
            }
            return
        }
        if fieldBox != naming.box {
            fieldBox = naming.box
            field.text = drawing.look.title
            field.isInUse = true
            field.isHidden = false
            field.onTab = { [weak self] in
                guard let self else { return }
                map.endNaming()
                // Without a name it is gone.
                if map.map[naming.box] != nil { map.addChild(of: naming.box, types: true) }
            }
            if field.superview == nil { controls.addSubview(field) }
            map.typed = field.text
            Task { [weak self] in
                await self?.window?.menuIsGone()
                // Someone can be done with it already.
                guard let self, fieldBox == naming.box, window != nil else { return }
                field.becomeFirstResponder()
                if !naming.isNew { field.selectAll(nil) }
            }
        }
        let area = onScreen(rect)
        field.font = MapBoxDrawing.font(drawing.look).withSize(MapBoxDrawing.font(drawing.look).pointSize * scale)
        let side = drawing.shownSide, wide = max(area.width, 330 * scale)
        field.textAlignment = side.alignment
        field.frame = CGRect(x: area.minX + (area.width - wide) * side.share, y: area.minY, width: wide, height: max(drawing.name, 44) * scale)
        field.layer.cornerRadius = MapBoxDrawing.corner * scale
        field.layer.borderWidth = 2.5
        field.layer.borderColor = tintColor.cgColor
    }

    /// One for all boxes. A new one for each would leave its keyboard behind.
    private func makeField() -> MapNameField {
        let made = MapNameField()
        made.placeholder = L("Name")
        made.returnKeyType = .done
        made.delegate = self
        made.accessibilityIdentifier = "map.name"
        made.addAction(UIAction { [weak self, weak made] _ in self?.map.typed = made?.text }, for: .editingChanged)
        made.isHidden = true
        return made
    }

    var letsPass: Bool {
        get { field.letsPass }
        set { field.letsPass = newValue }
    }

    /// Where someone types, in the coordinates of the page on screen.
    var typingFrame: CGRect? { fieldBox == nil ? nil : field.frame }

    func isTyping(at touch: UITouch) -> Bool { fieldBox != nil && touch.view?.isDescendant(of: field) == true }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        map.endNaming()
        return false
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        guard let naming = map.naming, naming.box == fieldBox else { return }
        Task { [weak self] in
            guard let self, map.naming == naming, fieldBox == naming.box, !field.isFirstResponder else { return }
            if let canvas, field.resumeEditing(afterFocusMovedTo: canvas) { return }
            map.endNaming()
        }
    }

    // MARK: Touches

    /// Whether a tap says something here: on a box, or on the paper to leave
    /// what was chosen.
    func hasBox(at place: CGPoint) -> Bool { box(at: place) != nil }

    func wantsTap(at place: CGPoint) -> Bool {
        guard shown?.isFixed == false else { return false }
        return box(at: place) != nil || map.naming != nil || map.connecting != nil || !map.chosen.isEmpty
    }

    /// A finger never writes, so it means the box. `place` is on the screen.
    func tapped(at place: CGPoint) {
        if scale > 0 { tapped(on: onPaper(place)) }
    }

    private func tapped(on point: CGPoint, isPen: Bool = false) {
        guard scale > 0, let shown, !shown.isFixed else { return }
        let id = shown.plan.box(at: point)
        if !shown.isRead, let words = line(at: point, isOnBox: id != nil) {
            map.pen.leave()
            return open(line: words)
        }
        if shown.isTest {
            if let id { map.changeTest { $0.open(id) } }
            return
        }
        // The pencil writes: it brings back the writing of what it touches.
        // Fingers choose and move.
        let written = isPen && !shown.isRead && !map.isChoosing && shown.connecting == nil ? map.pen.written(at: point) : nil
        map.pen.leave()
        if let written, map.pen.reopen(written.part, in: written.box) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            return
        }
        if !shown.isRead { becomeFirstResponder() }
        // On a small map the arrow is too small to touch, so it is only a part
        // of the box there. The same for everything else in a box.
        if let id, let rect = shown.plan.rects[id], let opener = shown.boxes[id]?.openerRect, opener.width * scale > 30, !map.isChoosing,
           shown.connecting == nil, opener.contains(CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)) {
            map.toggleContent(id)
            return
        }
        if let id, let rect = shown.plan.rects[id], let page = shown.boxes[id]?.page, !map.isChoosing, shown.connecting == nil, scale > 0.6,
           page.insetBy(dx: -10, dy: -8).contains(CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)), let slide = map.map[id]?.slide {
            model.wish = .source(slide)
            return
        }
        if let id, let rect = shown.plan.rects[id], let inside = shown.boxes[id]?.inside, inside.height * scale > 50, !map.isChoosing,
           shown.connecting == nil, inside.contains(CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)) {
            map.enter(id)
            return
        }
        if let id, let rect = shown.plan.rects[id], !map.isChoosing, shown.connecting == nil, scale > 0.6,
           let derivation = shown.boxes[id]?.derivation(at: CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)) {
            map.openDerivation(derivation, on: model)
            return
        }
        if !shown.isRead { map.tapped(id, isPen: isPen) }
    }

    /// `place` on the screen.
    func box(at place: CGPoint) -> UUID? { scale > 0 && shown?.isFixed == false ? shown?.plan.box(at: onPaper(place)) : nil }

    /// On the left of the middle, so its branch comes from the right.
    private func isLeft(_ id: UUID, _ shown: MapShown) -> Bool {
        let middle = map.map.middle.id
        return id != middle && (shown.plan.rects[id]?.midX ?? 0) < (shown.plan.rects[middle]?.midX ?? 0)
    }

    /// Which box one or two fingers hold. The points are on the screen.
    func hold(at points: [CGPoint], screen: CGSize) -> (id: UUID, hold: Grip.Hold)? {
        guard scale > 0, let shown, !shown.isFixed, !shown.isRead, !shown.isTest, shown.naming == nil, shown.connecting == nil else { return nil }
        func hold(_ id: UUID, isChosen: Bool) -> Grip.Hold? {
            guard let rect = shown.plan.rects[id] else { return nil }
            let area = onScreen(rect)
            return .at(
                points, area, isChosen: isChosen, points: canSize(id, shown) ? SizePoint.allCases : [], frame: Self.sizes(around: area),
                canMove: canDrag(id), screen: screen
            )
        }
        let chosen = shown.chosen.compactMap { id in hold(id, isChosen: true).map { (id: id, hold: $0) } }
        if let one = chosen.first(where: { !$0.hold.isBeside }) { return one }
        let middle = CGPoint(x: points.reduce(0) { $0 + $1.x } / CGFloat(points.count), y: points.reduce(0) { $0 + $1.y } / CGFloat(points.count))
        if let id = shown.plan.box(at: onPaper(middle)), !shown.chosen.contains(id), let one = hold(id, isChosen: false) { return (id, one) }
        return chosen.first
    }

    /// The middle holds the map: only by hand it can go elsewhere.
    private func canDrag(_ id: UUID) -> Bool { id != map.map.middle.id || !map.map.isTidy }

    // MARK: Dragging

    /// Everything that moves with the finger.
    var carried: Set<UUID> { drag?.all ?? [] }

    func begin(_ id: UUID, at start: CGPoint, now: CGPoint) {
        let tree = map.map
        if !map.chosen.contains(id) { map.chosen = map.isChoosing ? map.chosen.union([id]) : [id] }
        let ids = Set(tree.tops(of: map.chosen).map(\.id)).subtracting(tree.isTidy ? [tree.middle.id] : [])
        drag = Drag(lead: id, ids: ids, all: Set(ids.flatMap { tree.branch(of: $0).map(\.id) }), start: start, now: now)
        menu.hide()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        for id in drag?.all ?? [] { if let view = boxes[id] { bringSubviewToFront(view) } }
        bringSubviewToFront(mark)
        if let shown { showLines(shown, isSoft: false); showFolds(shown); showHandles(shown) }
        move(to: now)
    }

    func move(to place: CGPoint) {
        guard var drag, let shown else { return }
        drag.now = place
        let drop = MapDrop.at(onPaper(place), on: map.map, shown.plan, dragging: drag.ids)
        // By hand there is no order, only a place.
        if map.map.isTidy { drag.drop = drop } else if case .onto? = drop, shown.plan.box(at: onPaper(place)) != nil { drag.drop = drop } else { drag.drop = nil }
        let old = drag.guides
        drag.guides = drag.drop == nil ? lineUp(drag, shown) : nil
        if let new = drag.guides, new.places != old?.places { UISelectionFeedbackGenerator().selectionChanged() }
        let shift = drag.guides?.shift ?? .zero
        let move = CGAffineTransform(translationX: place.x - drag.start.x + shift.width * scale, y: place.y - drag.start.y + shift.height * scale)
        for id in drag.all {
            boxes[id]?.transform = move
            boxes[id]?.alpha = 0.8
        }
        self.drag = drag
        showMark(drag.drop, shown)
        show(guides: drag.guides)
    }

    /// Only by hand: a tidy map has its own places.
    private func lineUp(_ drag: Drag, _ shown: MapShown) -> MapGuides? {
        guard !map.map.isTidy, let rect = shown.plan.rects[drag.lead], scale > 0 else { return nil }
        let place = rect.offsetBy(dx: (drag.now.x - drag.start.x) / scale, dy: (drag.now.y - drag.start.y) / scale)
        let new = MapGuides(for: place, among: shown.plan.rects.filter { !drag.all.contains($0.key) }.map(\.value), near: 6 / scale)
        return new.lines.isEmpty ? nil : new
    }

    private func show(guides new: MapGuides?) {
        let path = CGMutablePath()
        for line in new?.lines ?? [] { path.addLines(between: line.map(onScreen)) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        guides.path = path
        guides.strokeColor = tintColor.cgColor
        CATransaction.commit()
    }

    /// Where it would go: a frame around a box, or a line beside one.
    private func showMark(_ drop: MapDrop?, _ shown: MapShown) {
        guard let drop, let rect = shown.plan.rects[drop.box] else {
            mark.isHidden = true
            return
        }
        mark.isHidden = false
        mark.layer.borderColor = tintColor.cgColor
        let area = onScreen(rect), gap = MapPlan.between / 2 * scale
        if case .onto = drop {
            mark.backgroundColor = .clear
            mark.layer.borderWidth = 3
            mark.layer.cornerRadius = MapBoxDrawing.corner * scale + 5
            mark.frame = area.insetBy(dx: -5, dy: -5)
            return
        }
        mark.backgroundColor = tintColor
        mark.layer.borderWidth = 0
        mark.layer.cornerRadius = 2
        let isBefore = if case .before = drop { true } else { false }
        let shape = map.map[drop.box]?.parent.map { map.map.shape(below: $0) } ?? .right
        switch shape {
        case .down, .timeLine, .frame:
            mark.frame = CGRect(x: (isBefore ? area.minX - gap : area.maxX + gap) - 2, y: area.minY, width: 4, height: area.height)
        case .right, .bothSides, .star, .list, .table:
            mark.frame = CGRect(x: area.minX, y: (isBefore ? area.minY - gap : area.maxY + gap) - 2, width: area.width, height: 4)
        }
    }

    func end(isDropped: Bool) {
        guard let drag else { return }
        self.drag = nil
        mark.isHidden = true
        show(guides: nil)
        let move = CGSize(width: (drag.now.x - drag.start.x) / scale, height: (drag.now.y - drag.start.y) / scale)
        for id in drag.all { boxes[id]?.transform = .identity }
        if let shown { show(shown) }
        guard isDropped else { return }
        // Held without a move: someone wants to do something with it.
        guard hypot(move.width, move.height) * scale > 8 else { return map.offer() }
        let shift = drag.guides?.shift ?? .zero
        map.drop(drag.ids, drag.drop, by: CGSize(width: move.width + shift.width, height: move.height + shift.height))
    }

    // MARK: Changing the size

    func beginSizing(_ id: UUID, _ grip: Grip) {
        guard let shown, let rect = shown.plan.rects[id], let drawing = shown.boxes[id] else { return }
        if !map.chosen.contains(id) { map.chosen = [id] }
        menu.hide()
        let isTidy = map.map.isTidy
        var anchor = CGPoint.zero
        if drawing.look.isMiddle {
            // It grows to all sides.
            anchor = CGPoint(x: 0.5, y: 0.5)
        } else if case .point(let point) = grip.part {
            // The other side stays where it is.
            anchor = CGPoint(x: point.x < 0 ? 1 : 0, y: point.y < 0 ? 1 : 0)
        } else {
            // On a tidy map the branch holds it, and by hand it follows the
            // fingers.
            anchor = isTidy ? CGPoint(x: isLeft(id, shown) ? 1 : 0, y: 0) : CGPoint(x: 0.5, y: 0.5)
        }
        sizing = Sizing(id: id, start: rect, least: map.inkRoom(in: rect), anchor: anchor, room: rect.size, rect: rect, drawing: drawing)
        if let view = boxes[id] { bringSubviewToFront(view) }
        showHandles(shown)
    }

    /// Its upper left corner goes elsewhere, and what is written in it with
    /// that.
    var movesCorner: Bool { sizing.map { $0.anchor != .zero } ?? false }

    /// How far, on the paper.
    var cornerMove: CGAffineTransform {
        guard let sizing else { return .identity }
        return CGAffineTransform(translationX: sizing.rect.minX - sizing.start.minX, y: sizing.rect.minY - sizing.start.minY)
    }

    func size(_ grip: Grip) {
        guard var sizing, scale > 0 else { return }
        let start = sizing.start, isMiddle = sizing.drawing.look.isMiddle, sides: CGFloat = isMiddle ? 2 : 1
        var size = start.size, move = CGSize.zero
        if case .point(let point) = grip.part {
            size.width += point.x * grip.move.width / scale * sides
            size.height += point.y * grip.move.height / scale * sides
        } else {
            let more = grip.growth / scale
            switch grip.way() {
            case .wide: size.width += more
            case .high: size.height += more
            case .both: size = CGSize(width: start.width * grip.factor, height: start.height * grip.factor)
            }
            if !map.map.isTidy, !isMiddle { move = CGSize(width: grip.move.width / scale, height: grip.move.height / scale) }
        }
        size = CGSize(width: max(size.width, sizing.least.width).rounded(), height: max(size.height, sizing.least.height).rounded())
        guard size != sizing.room || move != .zero else { return }
        sizing.room = size
        sizing.drawing = sizing.drawing.sized(to: size)
        let real = sizing.drawing.size.size
        sizing.rect = CGRect(
            x: start.minX + sizing.anchor.x * (start.width - real.width) + move.width,
            y: start.minY + sizing.anchor.y * (start.height - real.height) + move.height, width: real.width, height: real.height
        )
        self.sizing = sizing
        boxes[sizing.id]?.show(sizing.drawing, scale: scale, atOnce: true)
        boxes[sizing.id]?.place(in: sizing.rect, scale: scale)
        sizeFrame.frame = Self.sizes(around: onScreen(sizing.rect))
    }

    func endSizing(isDone: Bool) {
        guard let sizing else { return }
        self.sizing = nil
        if isDone, sizing.rect != sizing.start { map.resize(sizing.id, to: sizing.rect, room: sizing.room) }
        if let shown { show(shown) }
    }

    // MARK: Keyboard

    override var canBecomeFirstResponder: Bool { shown?.isTest == false && shown?.isFixed == false && shown?.isRead == false }

    // It takes keys as shortcuts. That is no reason for a keyboard, but without
    // this one comes up with every menu.
    private let noKeyboard = UIView()
    override var inputView: UIView? { noKeyboard }

    override var keyCommands: [UIKeyCommand]? {
        guard canBecomeFirstResponder, shown?.naming == nil else { return nil }
        let keys: [(String, Selector, String)] = [
            ("\t", #selector(keyChild), L("New Box Below")), ("\r", #selector(keyNeighbour), L("New Box Beside")),
            (" ", #selector(keyRename), L("Rename")), (UIKeyCommand.inputDelete, #selector(keyRemove), L("Delete")),
            ("\u{8}", #selector(keyRemove), L("Delete")),
            (UIKeyCommand.inputUpArrow, #selector(keyUp), ""), (UIKeyCommand.inputDownArrow, #selector(keyDown), ""),
            (UIKeyCommand.inputLeftArrow, #selector(keyLeft), ""), (UIKeyCommand.inputRightArrow, #selector(keyRight), ""),
            (UIKeyCommand.inputEscape, #selector(keyEscape), ""),
        ]
        let copying: [(String, Selector, String)] = [
            ("c", #selector(keyCopy), L("Copy")), ("v", #selector(keyPaste), L("Paste")), ("d", #selector(keyDuplicate), L("Duplicate")),
        ]
        return keys.map { key($0.0, [], $0.1, $0.2) } + copying.map { key($0.0, .command, $0.1, $0.2) }
    }

    private func key(_ input: String, _ flags: UIKeyModifierFlags, _ action: Selector, _ title: String) -> UIKeyCommand {
        let command = UIKeyCommand(input: input, modifierFlags: flags, action: action)
        command.title = title
        command.wantsPriorityOverSystemBehavior = true
        return command
    }

    @objc private func keyCopy() { if map.canCopy { map.wish = .copy } }
    @objc private func keyPaste() { map.wish = .paste }
    @objc private func keyDuplicate() { if map.canCopy { map.wish = .duplicate } }

    @objc private func keyChild() { map.addChild(types: true) }
    @objc private func keyNeighbour() { if let id = map.one?.id { map.addNeighbour(of: id, types: true) } else { map.addChild(types: true) } }
    @objc private func keyRename() { if let id = map.one?.id { map.rename(id) } }
    @objc private func keyRemove() { map.takeOff(map.chosen) }
    @objc private func keyUp() { map.step(0, -1) }
    @objc private func keyDown() { map.step(0, 1) }
    @objc private func keyLeft() { map.step(-1, 0) }
    @objc private func keyRight() { map.step(1, 0) }
    @objc private func keyEscape() { map.stopChoosing() }

    // MARK: VoiceOver

    override var accessibilityElements: [Any]? {
        get {
            // In reading order.
            map.map.rows().compactMap { boxes[$0.box.id] }
        }
        set {}
    }

    private func name(_ id: UUID) -> String { map.map[id]?.shownName ?? "" }
}

/// Lets through every touch that is not on one of the buttons.
final class MapControls: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
