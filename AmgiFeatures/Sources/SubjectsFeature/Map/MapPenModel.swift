//
//  MapPenModel.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import Observation
import PencilKit
import Theme
import UIKit

/// A map that is made with the pen alone: a rectangle becomes a box, a line
/// between two boxes connects them, and what is written turns into type once
/// the pen rests. Beside all boxes it gets one of its own. A loop around boxes
/// chooses them, and what is crossed out is gone.
@Observable @MainActor
final class MapPenModel {
    enum Keys {
        static let draws = "map.pen.draws"
        static let types = "map.pen.types"
        static let knows = "map.pen.knows"
        static let hands = "map.hands.knows"
    }

    /// The one line of the pen, also after "Undo" brought it back.
    private struct Mark: Hashable {
        var time: Date
        var points: Int

        init(_ stroke: PKStroke) {
            time = stroke.path.creationDate
            points = stroke.path.count
        }
    }

    /// Everything on the paper, looked at once. A full map has hundreds of
    /// lines and dozens of boxes, and asking again for each of them would keep
    /// the pen waiting.
    private struct Paper {
        struct Line {
            var stroke: PKStroke
            var mark: Mark
            var rect: CGRect
            var owner: UUID?
            /// On a sticky note or a picture. That belongs to no box and
            /// becomes none.
            var isOnItem = false
        }

        let lines: [Line]
        private let inside: [UUID: [Int]]

        /// - Parameter adopted: written beyond the edge of a box, but meant for
        ///   it. Without a box it is meant for a line, even where it runs over
        ///   one.
        @MainActor
        init(_ map: MapModel, _ adopted: [Mark: UUID?]) {
            let boxes = Boxes(map), papers = map.papers
            lines = map.ink.map { stroke in
                let rect = stroke.renderBounds, mark = Mark(stroke)
                if papers.contains(where: { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) }) {
                    return Line(stroke: stroke, mark: mark, rect: rect, isOnItem: true)
                }
                let meant = adopted[mark]
                if case .some(.none) = meant { return Line(stroke: stroke, mark: mark, rect: rect) }
                let owner = boxes.owner(of: rect) ?? meant?.flatMap { map.plan.rects[$0] == nil ? nil : $0 }
                return Line(stroke: stroke, mark: mark, rect: rect, owner: owner)
            }
            inside = Dictionary(grouping: lines.indices.filter { [lines] in lines[$0].owner != nil }) { [lines] in lines[$0].owner ?? UUID() }
        }

        /// What was written in a box, without the highlighter.
        func ink(in id: UUID) -> [Line] { (inside[id] ?? []).map { lines[$0] }.filter { $0.stroke.ink.inkType != .marker } }
    }

    /// For what the paper was made.
    private struct Looked: Equatable {
        let count: Int
        let last: Mark?
        let rects: [UUID: CGRect]

        @MainActor
        init(_ map: MapModel) {
            let ink = map.ink
            count = ink.count
            last = ink.last.map(Mark.init)
            rects = map.plan.rects
        }
    }

    /// The boxes that someone can write in, the smallest first.
    private struct Boxes {
        let all: [(id: UUID, rect: CGRect)]

        /// The map's own name is no place to write, once it has one.
        @MainActor
        init(_ map: MapModel) {
            let middle = map.map.middle
            all = map.plan.rects.filter { $0.key != middle.id || middle.title.isEmpty }.map { ($0.key, $0.value) }
                .sorted { $0.1.width * $0.1.height < $1.1.width * $1.1.height }
        }

        /// The smallest one below the middle of the line.
        func owner(of rect: CGRect) -> UUID? {
            let point = CGPoint(x: rect.midX, y: rect.midY)
            return all.first { $0.rect.contains(point) }?.id
        }
    }

    private struct Recent {
        var mark: Mark
        var points: [CGPoint]
        var end: Date
    }

    /// What was written in one box, ready for the readers.
    private struct Job {
        var name: [PKStroke] = []
        var content: [PKStroke] = []
        /// It goes on beside the last line of the content.
        var isBeside = false
        /// That part of it.
        var beside: [PKStroke] = []
        /// The name before, when more of it was written beside it.
        var title: String
        var strokes: [PKStroke] = []
        /// Everything that was in the box when it was read.
        var all: Set<Mark> = []
        var room: ClosedRange<CGFloat>
        /// The corner of the box.
        var corner: CGPoint
        var late: [Late] = []
    }

    /// Something small that was added to a line, such as a square.
    private struct Late {
        var part: MapPart
        /// Where the line is on the map.
        var place: CGRect
        var strokes: [PKStroke]
    }

    /// The last row in a box, for the next one that someone writes there.
    private struct Tail {
        var part: UUID
        var isFull: Bool
    }

    /// A part of a box with its own writing on the paper, so that someone can
    /// change it.
    private struct Open {
        let part: UUID, box: UUID
        let marks: Set<Mark>
        /// How its lines look.
        let shapes: [Shape]
        let letter: CGFloat
        let since: Date
        /// "Undo" brought it back. It stays like this until someone writes on.
        var isBack = false
    }

    /// A line of the pen wherever it lies. With a piece rubbed out of it, it is
    /// another one.
    private struct Shape: Hashable {
        let mark: Mark, width: Int, height: Int

        init(_ stroke: PKStroke) {
            mark = Mark(stroke)
            width = Int(stroke.renderBounds.width.rounded())
            height = Int(stroke.renderBounds.height.rounded())
        }

        static func all(_ strokes: [PKStroke]) -> [Shape] {
            strokes.map(Shape.init).sorted { ($0.mark.time, $0.width, $0.height) < ($1.mark.time, $1.width, $1.height) }
        }
    }

    /// Draws the formulas. It has to be on screen for that.
    let pictures = FormulaPage()
    /// Someone draws or writes, so the formulas are needed soon.
    private(set) var isAwake = false
    /// The boxes whose writing is being read.
    private(set) var reading: Set<UUID> = []
    /// Points on the screen for one on the paper.
    @ObservationIgnored var scale: CGFloat = 1
    /// The pencil only touched the map, at a point of the paper.
    @ObservationIgnored var onTap: ((CGPoint) -> Void)?
    /// What the line under the pen would do, and `nil` when it is only writing.
    @ObservationIgnored var onHint: ((MapPen.Hint?) -> Void)?

    /// The one that someone writes in.
    @ObservationIgnored private var active: UUID?
    @ObservationIgnored private var seen = Date.now
    @ObservationIgnored private var lastTouch = Date.distantPast
    @ObservationIgnored private let start = Date.now
    @ObservationIgnored private var recent: [Recent] = []
    @ObservationIgnored private var looked: (state: Looked, paper: Paper)?
    @ObservationIgnored private var lastLine: (end: CGPoint, time: Date)?
    /// When the last line was more than a dot.
    @ObservationIgnored private var lastWriting = Date.distantPast
    @ObservationIgnored private var tapping: Task<Void, Never>?
    /// When a finger touched something else.
    @ObservationIgnored private var left = Date.distantPast
    /// Turned into type once. When they are back, someone wants them so.
    @ObservationIgnored private var turned: Set<Mark> = []
    /// Beside a formula, and not clear yet. It is read again with what comes.
    @ObservationIgnored private var unclear: Set<Mark> = []
    /// Lines beyond the edge of the box they are meant for. `nil` for those on
    /// a line of the map.
    @ObservationIgnored private var adopted: [Mark: UUID?] = [:]
    /// Around the last line that was written.
    @ObservationIgnored private var lastWritten: (rect: CGRect, time: Date)?
    /// It was on a line of the map.
    @ObservationIgnored private var isAtLine = false
    /// Someone wants their writing as type, whatever is set.
    @ObservationIgnored private var asked: Set<UUID> = []
    /// Before the writing in them asked for more room.
    @ObservationIgnored private var drawn: [UUID: CGSize] = [:]
    @ObservationIgnored private var tails: [UUID: Tail] = [:]
    @ObservationIgnored private var open: [Open] = []
    /// The writing of those that were read, for "Undo".
    @ObservationIgnored private var closed: [UUID: (marks: Set<Mark>, shapes: [Shape])] = [:]
    /// Beside the boxes, and no words: such as a sketch. With more of it, it is
    /// read once more.
    @ObservationIgnored private var unread: Set<Set<Mark>> = []
    /// The map while a line is drawn.
    @ObservationIgnored private var hinting: (pen: MapPen, last: Date, hint: MapPen.Hint?)?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var queue: Task<Void, Never>?
    /// In the queue, and not begun yet.
    @ObservationIgnored private var waiting: Set<UUID> = []
    @ObservationIgnored private weak var map: MapModel?
    @ObservationIgnored private weak var model: DocumentModel?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let tick = UIImpactFeedbackGenerator(style: .light)

    /// The box that someone writes in waits longer than the others.
    private static let think = 1.5
    /// Whoever writes on so soon and so close is still in the same box.
    private static let goesOn: TimeInterval = 4
    /// Nobody writes on after a moment as long as this.
    private static let still: TimeInterval = 0.5
    /// Lines with more time between them are no rectangle together. The sides
    /// of one that meet at a corner can take their time.
    private static let together: TimeInterval = 3, sides: TimeInterval = 15
    /// A dot this soon after a line belongs to the writing.
    private static let dots: TimeInterval = 1.5
    /// Whoever writes goes on sooner than this after a dot.
    private static let tap = Duration.milliseconds(300)

    init(map: MapModel, model: DocumentModel?, defaults: UserDefaults = .standard) {
        self.map = map
        self.model = model
        self.defaults = defaults
    }

    /// The hand that writes also touches the paper. That means nothing.
    var isResting: Bool { model?.tools.isWriting != true && Date.now.timeIntervalSince(lastTouch) > Self.still }

    var draws: Bool { defaults.object(forKey: Keys.draws) as? Bool ?? true }
    private var types: Bool { defaults.object(forKey: Keys.types) as? Bool ?? true }

    /// The pen comes down, or goes up.
    func touched() {
        lastTouch = .now
        isAwake = true
    }

    /// Someone touches something else, so what they wrote is finished.
    func leave() {
        left = .now
        turnLoose()
        turnOpen(all: true)
        guard let before = active else { return }
        active = nil
        turn([before])
    }

    // MARK: While someone draws

    /// What was on the map after the last line, or the pen would wait for it at
    /// the beginning of the next one. Only good enough for a hint.
    private func paper(of map: MapModel) -> Paper {
        if let looked, looked.state == Looked(map) { return looked.paper }
        return Paper(map, adopted)
    }

    /// - Parameter points: of the line so far, and `nil` at its end.
    func trail(_ points: [CGPoint]?) {
        guard let points, let map, draws, !map.isFixed, model?.mode == .write else {
            if hinting?.hint != nil { onHint?(nil) }
            hinting = nil
            return
        }
        // It does not have to know every step of the pen.
        guard points.count > 8, Date.now.timeIntervalSince(hinting?.last ?? .distantPast) > 0.04 else { return }
        if hinting == nil {
            var pen = MapPen(boxes: map.plan.rects, scale: scale)
            pen.empty = empty(on: map, paper(of: map))
            hinting = (pen, .now, nil)
        }
        hinting?.last = .now
        let hint = hinting?.pen.hint(for: points)
        guard hint != hinting?.hint else { return }
        hinting?.hint = hint
        onHint?(hint)
    }

    // MARK: After every line of the pen

    /// The paper has another line, or one less.
    func inkChanged() {
        guard let map, let model, !map.isFixed, model.mode != .test else { return }
        if model.mode == .write { isAwake = true }
        pause?.cancel()
        looking?.cancel()
        looking = Task { [weak self] in
            // A line that is being drawn would get lost.
            repeat { try? await Task.sleep(for: .milliseconds(30)) } while !Task.isCancelled && self?.model?.tools.isWriting == true
            guard !Task.isCancelled else { return }
            self?.look()
        }
    }

    private func look() {
        guard let map else { return }
        var paper = Paper(map, adopted)
        looked = (Looked(map), paper)
        openWhatCameBack(paper, on: map)
        noteWhatCameBack(paper)
        guard model?.mode == .write else { return }
        let fresh = paper.lines.filter { $0.mark.time > seen }.sorted { $0.mark.time < $1.mark.time }
        guard let last = fresh.last else { return rest() }
        tapping?.cancel()
        seen = last.mark.time
        if onTap != nil, fresh.count == 1, isDot(last) {
            // A finger that draws leaves a dot too, but its tap was heard.
            let isHeard = draws && Date.now.timeIntervalSince(left) < 0.7, isTap = isOnWritten(last) || (draws && isAlone(last, on: paper))
            if isHeard { remove(last) } else if isTap { tap(last) }
            if isHeard || isTap { return rest() }
        }
        lastWriting = last.mark.time
        model?.questions.penMoves()
        // Whoever draws on is done with the boxes they chose.
        if map.hasBar || !map.chosen.isEmpty || map.connecting != nil || map.naming != nil { map.stopChoosing() }
        var written: [Paper.Line] = []
        for line in fresh {
            let wish = model?.tools.wish(of: line.stroke, among: paper.lines.map(\.stroke))
            if case .crossOut(_, let scribble, let gone)? = wish, crossOut(line, scribble, gone, on: paper) {
                paper = Paper(map, adopted)
            } else if line.isOnItem {
                continue
            } else if line.stroke.ink.inkType != .marker, draws, take(line, on: paper) {
                paper = Paper(map, adopted)
            } else if case .clean(_, _, let isStraight)? = wish, let wish {
                map.change(ink: { wish.applied(to: $0) }) { _ in }
                paper = Paper(map, adopted)
                let clean = paper.lines.filter { $0.mark.time == line.mark.time }
                // A straight line can be the bar of a fraction. In a box all of it
                // is writing.
                if isStraight || line.owner != nil || active.map({ isNear(line.rect, $0, on: map) }) == true {
                    written += clean
                } else {
                    turned.formUnion(clean.map(\.mark) + [line.mark])
                }
            } else if line.stroke.ink.inkType != .marker {
                written.append(line)
            }
        }
        settle(written, on: paper)
        rest()
    }

    /// With the pencil in the hand people also choose a box with it. That is a
    /// dot far from all writing.
    private func isDot(_ line: Paper.Line) -> Bool {
        let dot = MapPen.around(InkStroke.strokes(of: line.stroke).flatMap(\.points))
        return !dot.isNull && max(dot.width, dot.height) * scale <= 8 && line.stroke.ink.inkType != .marker && line.stroke.path.last?.timeOffset ?? 0 < 0.3
    }

    private func isAlone(_ line: Paper.Line, on paper: Paper) -> Bool {
        let near = 44 / scale
        guard line.mark.time.timeIntervalSince(lastWriting) > Self.dots else { return false }
        return !paper.lines.contains { $0.mark != line.mark && $0.rect.insetBy(dx: -near, dy: -near).intersects(line.rect) }
    }

    /// On type that was writing before.
    private func isOnWritten(_ line: Paper.Line) -> Bool {
        line.mark.time.timeIntervalSince(lastWriting) > Self.dots && written(at: CGPoint(x: line.rect.midX, y: line.rect.midY)) != nil
    }

    private func remove(_ line: Paper.Line) { map?.change(ink: Self.without([line.mark]), isStep: false) { _ in } }

    /// It is one when nothing follows.
    private func tap(_ line: Paper.Line) {
        tapping = Task { [weak self] in
            try? await Task.sleep(for: Self.tap)
            guard !Task.isCancelled, let self, model?.tools.isWriting != true else { return }
            remove(line)
            onTap?(CGPoint(x: line.rect.midX, y: line.rect.midY))
        }
    }

    /// The smallest thing below the line that can be meant: a whole box only
    /// when the line goes beyond it. Returns whether something is gone now.
    private func crossOut(_ line: Paper.Line, _ scribble: Scribble, _ gone: [PKStroke], on paper: Paper) -> Bool {
        guard let map else { return false }
        let all = gone + [line.stroke], left = Self.without(Set(all.map(Mark.init))), pen = MapPen(boxes: map.plan.rects, scale: scale), plan = map.plan
        let boxes = pen.boxes(below: scribble).subtracting([map.map.middle.id])
        if !boxes.isEmpty {
            map.takeOff(boxes, ink: left)
        } else if !gone.isEmpty {
            map.turn(all, left: left) { _ in }
        } else if let new = plan.rects.lazy.compactMap({ id, rect in
            map.map[id].flatMap { map.artist.boxes[id]?.left(of: $0, scribble, corner: rect.origin) }
        }).first {
            map.turn(all, left: left) { $0.change(new.id) { $0 = new } }
        } else if let model, model.crossOut(line.stroke, scribble, [], on: model.key(of: 0)) {
            // Something that was put on the map beside its boxes.
        } else {
            let words = pen.words(below: scribble, on: plan, map.map)
            guard words.isEmpty else {
                map.turn(all, left: left) { for id in words { $0.name(line: id, nil) } }
                recent = []
                tick.impactOccurred()
                return true
            }
            let (above, between) = pen.lines(below: scribble, on: plan)
            guard !above.isEmpty || !between.isEmpty else { return false }
            map.turn(all, left: left) {
                if !above.isEmpty, $0.isTidy { $0.keepPlaces(plan) }
                for id in above { $0.cut(above: id) }
                $0.lines.removeAll { between.contains($0.id) }
            }
        }
        recent = []
        tick.impactOccurred()
        return true
    }

    /// Returns whether the line was more than writing.
    private func take(_ line: Paper.Line, on paper: Paper) -> Bool {
        guard let map else { return false }
        let stroke = line.stroke, mark = line.mark, time = mark.time
        let points = InkStroke.strokes(of: stroke).flatMap(\.points)
        guard points.count > 1 else { return false }
        let end = time.addingTimeInterval(stroke.path.last?.timeOffset ?? 0)
        var pen = MapPen(boxes: map.plan.rects, scale: scale)
        if let last = recent.last {
            let gap = time.timeIntervalSince(last.end)
            if gap > Self.sides || (gap > Self.together && !pen.isNextSide(points, after: recent.map(\.points))) { recent = [] }
        }
        recent = (recent + [Recent(mark: mark, points: points, end: end)]).suffix(MapPen.mostLines)

        if let line = lastLine, time.timeIntervalSince(line.time) < 2.5, pen.isHead(points, ofLineTo: line.end) {
            map.turn([stroke], isStep: false, left: Self.without([mark])) { _ in }
            return true
        }
        pen.empty = empty(on: map, paper)
        switch pen.meaning(of: recent.map(\.points)) {
        case .writing: return false
        case .box(let rect, let lines):
            let marks = Set(recent.suffix(lines).map(\.mark)), old = pen.replaced(by: rect)
            var new: UUID?
            draw(marks, on: map) {
                // The middle has its frame and its place already.
                if let old { if old != $0.middle.id { $0.put(old, in: rect) } } else { new = $0.draw(rect) }
            }
            go(to: old ?? new)
        case .choice(let ids, let lines):
            let marks = Set(recent.suffix(lines).map(\.mark))
            map.turn(map.ink.filter { marks.contains(Mark($0)) }, isStep: false, left: Self.without(marks)) { _ in }
            go(to: nil)
            map.choose(ids)
        case .line(let from, let to):
            draw([mark], on: map) { $0.link(from, to) }
            lastLine = (points.last ?? .zero, end)
        case .branch(let from, let place):
            var new: UUID?
            let rect = pen.place(from: from, end: place)
            draw([mark], on: map) { new = $0.draw(rect, under: from) }
            go(to: new)
            lastLine = (place, end)
        }
        recent = []
        tick.impactOccurred()
        return true
    }

    /// The lines go, and a box or a line comes. That is one step back.
    private func draw(_ marks: Set<Mark>, on map: MapModel, _ change: (inout MindMap) -> Void) {
        let plan = map.plan
        map.turn(map.ink.filter { marks.contains(Mark($0)) }, left: Self.without(marks)) {
            // Boxes stay where someone draws them.
            if $0.isTidy { $0.keepPlaces(plan) }
            change(&$0)
        }
        defaults.set(true, forKey: Keys.knows)
    }

    private static func without(_ marks: Set<Mark>) -> ([PKStroke]) -> [PKStroke] { { $0.filter { !marks.contains(Mark($0)) } } }

    /// Drawn, with nothing in them.
    private func empty(on map: MapModel, _ paper: Paper) -> Set<UUID> {
        let bare = map.map.boxes.filter {
            ($0.room != nil || $0.isTopic) && $0.isBare
        }
        guard !bare.isEmpty else { return [] }
        let written = paper.lines.map(\.rect)
        return Set(bare.map(\.id).filter { id in
            guard let rect = map.plan.rects[id] else { return false }
            return !written.contains { rect.insetBy(dx: 6, dy: 6).contains(CGPoint(x: $0.midX, y: $0.midY)) && !Self.isOutline($0, of: rect) }
        })
    }

    /// The rectangle over an empty box is on the paper already.
    private static func isOutline(_ ink: CGRect, of box: CGRect) -> Bool { ink.width > box.width * 0.5 && ink.height > box.height * 0.5 }

    // MARK: Which box

    private func settle(_ written: [Paper.Line], on paper: Paper) {
        guard let map, types, !written.isEmpty else { return }
        // Some became the side of a box after all.
        let there = Set(paper.lines.map(\.mark))
        for line in written where there.contains(line.mark) {
            let rect = line.rect
            // A box can have become larger by the line before.
            var owner = Boxes(map).owner(of: rect)
            if isAtLine ? isNext(rect, at: line.mark.time, isInBox: owner != nil) : owner == nil && isForLine(rect, at: line.mark.time, on: map) {
                isAtLine = true
                owner = nil
                adopted[line.mark] = .some(nil)
            } else {
                isAtLine = false
                if owner == nil, let active, isNear(rect, active, on: map) || goesOn(rect, at: line.mark.time) {
                    owner = active
                    adopted[line.mark] = active
                }
            }
            go(to: owner)
            lastWritten = (rect, line.mark.time)
            if let owner { makeRoom(for: rect, in: owner, on: map) }
        }
    }

    /// The next letter of a word, or the next word right behind it.
    /// - Parameter isInBox: there only a letter counts. A word is one for the
    ///   box.
    private func isNext(_ rect: CGRect, at time: Date, isInBox: Bool = false) -> Bool {
        guard let last = lastWritten, time.timeIntervalSince(last.time) < (isInBox ? 1.2 : Self.goesOn) else { return false }
        let isInRow = rect.minY < last.rect.maxY + 12 / scale && rect.maxY > last.rect.minY - 12 / scale, gap = (isInBox ? 12 : 40) / scale
        return isInRow && rect.minX < last.rect.maxX + gap && rect.maxX > last.rect.minX - gap
    }

    /// Someone begins to write on a line between two boxes, and does not go on
    /// with a row in one of them. Right before a new box they mean its name.
    private func isForLine(_ rect: CGRect, at time: Date, on map: MapModel) -> Bool {
        if active != nil, isNext(rect, at: time) { return false }
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        if let active, let box = map.plan.rects[active], middle.x < box.minX, MapPen.distance(box, middle) * scale < 20 { return false }
        return MapPen.way(at: [rect], scale: scale, map.map.ways(on: map.plan).map(\.points)) != nil
    }

    /// A line that got longer than its box, for example.
    private func goesOn(_ rect: CGRect, at time: Date) -> Bool {
        guard let last = lastWritten, time.timeIntervalSince(last.time) < Self.goesOn else { return false }
        return last.rect.insetBy(dx: -70 / scale, dy: -40 / scale).intersects(rect)
    }

    /// The writing in the box before is finished. It still waits until the pen
    /// rests: a map that changes in the middle of a word is in the way.
    private func go(to id: UUID?) { active = id }

    private func isNear(_ rect: CGRect, _ id: UUID, on map: MapModel) -> Bool {
        guard let box = map.plan.rects[id] else { return false }
        return box.insetBy(dx: -34 / scale, dy: -34 / scale).intersects(rect)
    }

    private func makeRoom(for rect: CGRect, in id: UUID, on map: MapModel) {
        // On a tidy map the others would move away under the pen. There it
        // grows when the writing is type.
        guard !map.map.isTidy || map.map.boxes.count == 1, let box = map.plan.rects[id] else { return }
        let wanted = rect.insetBy(dx: -10, dy: -8)
        guard wanted.maxX > box.maxX || wanted.maxY > box.maxY else { return }
        if drawn[id] == nil { drawn[id] = map.map[id]?.room ?? .zero }
        // Some more, or it would grow with every letter.
        let more = CGRect(x: wanted.minX, y: wanted.minY, width: wanted.width + (wanted.maxX > box.maxX ? 60 : 0), height: wanted.height + (wanted.maxY > box.maxY ? 30 : 0))
        map.grow(id) { $0.makeRoom(for: more, in: id, box) }
    }

    // MARK: When

    private func rest() {
        guard types || !open.isEmpty || map?.isCrowded == true else { return }
        pause?.cancel()
        pause = Task { [weak self] in
            guard let tools = self?.model?.tools, await tools.rests() else { return }
            self?.model?.questions.penRests()
            self?.turnAll(but: self?.active)
            guard self?.active != nil || self?.hasLoose == true || self?.open.isEmpty == false || self?.map?.isCrowded == true else { return }
            // Someone may only think, and the box would move under the pen.
            guard await tools.rests(share: Self.think) else { return }
            self?.turnOpen()
            self?.turnAll()
            self?.turnLoose()
            // Mostly the reading did it already.
            await self?.queue?.value
            guard !Task.isCancelled, self?.map?.isCrowded == true, await tools.rests() else { return }
            self?.map?.makeWay()
        }
    }

    /// The pen is put away, so everything that waits is finished.
    func finish() {
        active = nil
        turnOpen(all: true)
        guard types else {
            map?.makeWay()
            return
        }
        turnAll()
        turnLoose()
    }

    /// What was left as it was written when the map was closed.
    func opened() {
        guard let map, !map.isFixed else { return }
        findOpen(on: map)
        guard types else { return }
        let paper = Paper(map, adopted)
        guard map.map.boxes.contains(where: { !written(in: $0.id, on: map, paper).isEmpty }) else { return }
        isAwake = true
        turnAll()
    }

    /// Everything becomes type now, whatever someone chose for while they
    /// write, and this waits for it.
    func readAll() async {
        guard let map else { return }
        active = nil
        turnOpen(all: true)
        let paper = Paper(map, adopted)
        for id in map.map.rows(all: true).map(\.box.id) where !paper.ink(in: id).isEmpty { turnIntoType(id) }
        turnLoose()
        await queue?.value
    }

    func hasWriting(in id: UUID) -> Bool { map.map { !Paper($0, adopted).ink(in: id).isEmpty } ?? false }

    /// Also a box whose writing someone wanted to keep.
    func turnIntoType(_ id: UUID) {
        guard let map else { return }
        isAwake = true
        asked.insert(id)
        turned.subtract(Paper(map, adopted).ink(in: id).map(\.mark))
        turn([id])
    }

    private func turnAll(but kept: UUID? = nil) {
        guard let map else { return }
        let paper = Paper(map, adopted)
        turn(map.map.rows().map(\.box.id).filter { $0 != kept && !written(in: $0, on: map, paper).isEmpty })
    }

    private func turn(_ ids: [UUID]) {
        let ids = ids.filter { (types || asked.contains($0)) && !waiting.contains($0) }
        guard !ids.isEmpty else { return }
        waiting.formUnion(ids)
        // Behind the pen, which always comes first.
        queue = Task(priority: .utility) { [weak self, before = queue] in
            await before?.value
            for id in ids {
                self?.waiting.remove(id)
                await self?.turn(id)
                self?.asked.remove(id)
            }
        }
    }

    // MARK: Which lines

    /// Everything in a box that waits to become type.
    private func written(in id: UUID, on map: MapModel, _ paper: Paper) -> [PKStroke] {
        let taken = Set(open.filter { $0.box == id }.flatMap { ink(of: $0, on: map) }.map(Mark.init))
        let all = paper.ink(in: id).filter { !taken.contains($0.mark) }
        guard !all.isEmpty, let box = map.map[id] else { return [] }
        if asked.contains(id) { return all.map(\.stroke) }
        let new = all.filter { $0.mark.time > start && !turned.contains($0.mark) }
        // With something new in it the box is read again as a whole.
        let isDrawn = box.room != nil || box.isTopic
        guard !new.isEmpty || (isDrawn && box.staysWritten != true && !all.contains { turned.contains($0.mark) }) else { return [] }
        return all.filter { isDrawn || ($0.mark.time > start && !turned.contains($0.mark)) || unclear.contains($0.mark) }.map(\.stroke)
    }

    /// "Undo" brought the writing back: then it stays, also the next time.
    private func noteWhatCameBack(_ paper: Paper) {
        guard let map, !turned.isEmpty else { return }
        let back = Set(paper.lines.filter { turned.contains($0.mark) }.compactMap(\.owner))
        let boxes = back.filter { map.map[$0]?.staysWritten != true }
        guard !boxes.isEmpty else { return }
        map.change(ink: nil, isStep: false) { map in boxes.forEach { map.change($0) { $0.staysWritten = true } } }
    }

    private func job(for id: UUID, on map: MapModel) -> Job? {
        guard let rect = map.plan.rects[id], let drawing = map.artist.boxes[id], let box = map.map[id] else { return nil }
        let strokes = written(in: id, on: map, Paper(map, adopted))
        guard !strokes.isEmpty else { return nil }
        let ink = strokes.map { InkStroke.strokes(of: $0) }, bounds = ink.map(\.bounds)
        let owner = ink.indices.flatMap { number in ink[number].map { _ in number } }
        // A stroke with a gap in it is still one stroke.
        let lines = InkLines.numbers(ink.flatMap(\.self)).map { row in Set(row.map { owner[$0] }).sorted() }.filter { !$0.isEmpty }
        let around = lines.map { line in line.dropFirst().reduce(bounds[line[0]]) { $0.around(bounds[$1]) }.offsetBy(dx: -rect.minX, dy: -rect.minY) }
        let space = MapBoxInk(
            size: rect.size, bar: drawing.nameRoom, hasName: !box.title.isEmpty, nameEnd: drawing.nameEnd, end: drawing.end, beside: drawing.beside
        )
        func all(_ numbers: [Int]) -> [PKStroke] { numbers.flatMap { lines[$0].map { strokes[$0] } } }
        // What was forgotten in a line is read together with it.
        var late: [Late] = [], isLate: Set<Int> = []
        for line in drawing.oneLiners where line.part.written != nil {
            let own = around.indices.filter { !isLate.contains($0) && LateInk.isLate(around[$0], for: line.place, size: 20) }
            guard !own.isEmpty else { continue }
            isLate.formUnion(own)
            late.append(Late(part: line.part, place: line.place.offsetBy(dx: rect.minX, dy: rect.minY), strokes: all(own)))
        }
        let rest = around.indices.filter { !isLate.contains($0) }
        // In the empty middle all of it is what the map is about.
        var sorted = box.isTopic ? MapBoxInk.Sorted(name: rest) : space.sorted(rest.map { around[$0] })
        if !box.isTopic { sorted = sorted.numbered(rest) }
        guard !sorted.isEmpty || !late.isEmpty else { return nil }
        return Job(
            name: all(sorted.name), content: all(sorted.beside + sorted.content), isBeside: !sorted.beside.isEmpty, beside: all(sorted.beside),
            title: box.title, strokes: all(sorted.all),
            all: Set(strokes.map(Mark.init)), room: (rect.minX + MapBoxDrawing.side)...(rect.maxX - MapBoxDrawing.side), corner: rect.origin, late: late
        )
    }

    // MARK: Into type

    private func turn(_ id: UUID) async {
        let isAsked = asked.contains(id)
        await penIsUp()
        // Someone wrote on. Then this comes again when the pen rests.
        guard isAsked || active != id || model?.tools.isResting == true else { return }
        guard let map, let model, var job = job(for: id, on: map) else { return }
        reading.insert(id)
        defer { reading.remove(id) }
        let folder = model.folder, reader = WritingReader(), isWord = KnownWords.check()
        let name = await Self.name(in: job.name, reader)
        var longer = await longer(job.late, reader, isWord, folder)
        // More of a formula is read together with the old ink: alone, "+ 2" or
        // a bar says little.
        let formula = job.isBeside ? map.map[id]?.parts.last : nil
        if let formula, case .formula = formula.content, let place = map.artist.boxes[id]?.oneLiners.first(where: { $0.part.id == formula.id })?.place,
           let more = await self.longer(
               [Late(part: formula, place: place.offsetBy(dx: job.corner.x, dy: job.corner.y), strokes: job.beside)], reader, isWord, folder
           ).first {
            longer.append(more)
            let gone = Set(job.beside.map(Mark.init))
            job.content.removeAll { gone.contains(Mark($0)) }
            job.isBeside = false
        }
        let found = await Self.lines(in: job.content, reader)
        var lines = WrittenText.lines(of: found.lines, room: job.room, isWord: isWord), made: [MapWritten] = [], hasBefore = false
        // It cannot be read yet. Below the formula it would be in the wrong
        // line, so it stays where it was written.
        var waits: (row: [ReadLine], strokes: [PKStroke])?
        if job.isBeside, let first = lines.first, case .formula(let old, _)? = formula?.content {
            if first.isUnsure {
                waits = (first.lines.map { found.lines[$0] }, first.lines.flatMap { found.strokes[$0] })
                lines.removeFirst()
                job.isBeside = false
            } else {
                // Words behind a formula make a line of words with one in it.
                lines[0].pieces = first.formula.map { [.formula(old + " " + $0)] } ?? [.formula(old)] + first.pieces
                hasBefore = true
            }
        }
        for line in lines {
            made.append(await MapWritten(line, strokes: line.lines.flatMap { found.strokes[$0] }, pictures: pictures, folder: folder))
            if line.isUnsure { made[made.count - 1].guesses = Self.asked(in: line.lines.map { found.lines[$0] })?.guesses(among: reader.formulas) ?? [] }
        }
        if hasBefore { made[0].hasBefore = true }
        // Nothing on the map moves while someone writes on it.
        if isAsked { await penIsUp() } else { await model.tools.rests() }
        // Meanwhile someone can have written more, rubbed it out or closed it.
        guard let now = self.map, self.model != nil, now.plan.rects[id] != nil else { return }
        let used = job.name + job.content, late = longer.flatMap(\.strokes)
        guard Set(written(in: id, on: now, Paper(now, adopted)).map(Mark.init)) == job.all, now.map[id]?.title == job.title else { return rest() }
        // "V(s) =" is not done. It waits until the pen goes elsewhere.
        if !isAsked, active == id, found.lines.contains(where: \.isUnfinished) { return }
        // What could not be read would be the same the next time.
        turned.formUnion(job.late.flatMap(\.strokes).map(Mark.init))
        if let waits, let formula {
            let marks = Set(waits.strokes.map(Mark.init))
            turned.formUnion(marks)
            unclear.formUnion(marks)
            job.strokes.removeAll { marks.contains(Mark($0)) }
            askBeside(formula.id, waits.row, waits.strokes, in: id, reader)
        }
        guard name != nil || !made.isEmpty || !longer.isEmpty else {
            turned.formUnion(used.map(Mark.init))
            return
        }
        unclear.subtract((used + late).map(Mark.init))
        put(name, made, longer, job, in: id, on: now, folder)
        for (written, line) in zip(made, lines) where !written.guesses.isEmpty {
            ask(about: written, line.lines.map { found.lines[$0] }, in: id, of: now)
        }
    }

    // MARK: Beside the boxes

    private var hasLoose: Bool { map.map { !loose(on: $0, Paper($0, adopted)).isEmpty } ?? false }

    /// What was written beside all boxes, one for each place.
    private struct Loose {
        /// At this line it says what the line means. Without one it is on
        /// empty paper.
        var line: UUID?
        var strokes: [PKStroke]

        var marks: Set<Mark> { Set(strokes.map(Mark.init)) }
    }

    private func loose(on map: MapModel, _ paper: Paper) -> [Loose] {
        guard types, draws, !map.isFixed else { return [] }
        let taken = Set(open.flatMap { ink(of: $0, on: map) }.map(Mark.init))
        let lines = paper.lines.filter { !taken.contains($0.mark) && $0.owner == nil && !$0.isOnItem && $0.stroke.ink.inkType != .marker && $0.mark.time > start && !turned.contains($0.mark) }
        guard !lines.isEmpty else { return [] }
        let ways = map.map.ways(on: map.plan), points = ways.map(\.points), rects = lines.map(\.rect)
        return MapPen.places(of: rects, scale: scale).map { place in
            let way = MapPen.way(at: place.map { rects[$0] }, scale: scale, points)
            return Loose(line: way.map { ways[$0].line }, strokes: place.map { lines[$0].stroke })
        }.filter { !unread.contains($0.marks) }
    }

    private func turnLoose() {
        guard let map else { return }
        let places = loose(on: map, Paper(map, adopted))
        guard !places.isEmpty else { return }
        queue = Task(priority: .utility) { [weak self, before = queue] in
            await before?.value
            for place in places {
                if let line = place.line { await self?.name(line, by: place) } else { await self?.makeBox(of: place.strokes) }
            }
        }
    }

    private func isLoose(_ marks: Set<Mark>, at line: UUID?) -> Bool {
        map.map { map in loose(on: map, Paper(map, adopted)).contains { $0.line == line && $0.marks == marks } } == true
    }

    /// The longest name of a line. More than that is no name.
    private static let mostSigns = 40

    /// A few words at a line say what it means. Anything else stays as it was
    /// written.
    private func name(_ line: UUID, by place: Loose) async {
        let marks = place.marks
        await penIsUp()
        guard let model, isLoose(marks, at: line) else { return }
        let found = await Self.lines(in: place.strokes, WritingReader()).lines
        await model.tools.rests()
        guard let map, self.model != nil, isLoose(marks, at: line) else { return rest() }
        let read = found.compactMap { $0.isUnsure ? nil : $0.plain }.joined(separator: " ")
        // Someone wrote a second word a bit later.
        let words = [map.map.line(line)?.words ?? "", read].filter { !$0.isEmpty }.joined(separator: " ")
        guard found.allSatisfy({ !$0.isUnsure && $0.plain != nil }), read.count(where: { $0.isLetter || $0.isNumber }) > 1, words.count <= Self.mostSigns else {
            unread.insert(marks)
            return
        }
        turned.formUnion(marks)
        map.turn(place.strokes, left: Self.without(marks)) { $0.name(line: line, words) }
    }

    /// Words and formulas on empty paper get a box around them. A drawing stays
    /// a drawing.
    private func makeBox(of strokes: [PKStroke]) async {
        let marks = Set(strokes.map(Mark.init))
        await penIsUp()
        func isStillThere() -> Bool { isLoose(marks, at: nil) }
        // Someone wrote on. Then this comes again when the pen rests.
        guard let model, isStillThere() else { return }
        let folder = model.folder, reader = WritingReader(), isWord = KnownWords.check()
        let found = await Self.lines(in: strokes, reader), lines = WrittenText.lines(of: found.lines, isWord: isWord)
        var made: [MapWritten] = []
        for line in lines {
            made.append(await MapWritten(line, strokes: line.lines.flatMap { found.strokes[$0] }, pictures: pictures, folder: folder))
            if line.isUnsure { made[made.count - 1].guesses = Self.asked(in: line.lines.map { found.lines[$0] })?.guesses(among: reader.formulas) ?? [] }
        }
        await model.tools.rests()
        guard let map, self.model != nil, isStillThere() else { return rest() }
        // "V(s) =" is not done, and a sketch never will be.
        guard MapWritten.isText(made), !found.lines.contains(where: \.isUnfinished) else {
            unread.insert(marks)
            return
        }
        var box = MapBox(title: "")
        do {
            if lines.count == 1, lines[0].lines.count == 1, let name = made[0].name {
                box.title = name
                box.written = try MapWritten.file(strokes, in: folder)
            } else {
                try box.add(made, isBeside: false, goesOn: false, isWord: isWord, in: folder)
            }
        } catch {
            // The disk is full, for example. The writing stays then.
            return
        }
        let area = MapPen.around(strokes.map(\.renderBounds)), plan = map.plan
        turned.formUnion(marks)
        map.turn(strokes, left: Self.without(marks)) {
            if $0.isTidy { $0.keepPlaces(plan) }
            $0.add(box, from: CGPoint(x: area.minX - MapBoxDrawing.side, y: area.minY - 10))
        }
        // Whoever writes on beside it means the same box.
        active = box.id
        tails[box.id] = box.parts.last.map { Tail(part: $0.id, isFull: false) }
        for (written, line) in zip(made, lines) where !written.guesses.isEmpty {
            ask(about: written, line.lines.map { found.lines[$0] }, in: box.id, of: map)
        }
    }

    // MARK: Questions

    /// The only formula that is not sure. With two of them one answer would
    /// not be enough for the row.
    nonisolated static func asked(in row: [ReadLine]) -> ReadLine? {
        let unsure = row.filter(\.isUnsure)
        return unsure.count == 1 && unsure[0].kind == .formula ? unsure[0] : nil
    }

    /// Someone says which formula it is, or it stays as it was written.
    private func ask(about written: MapWritten, _ row: [ReadLine], in id: UUID, of map: MapModel) {
        guard let line = Self.asked(in: row) else { return }
        let part = written.id
        model?.questions.ask(FormulaQuestions.Question(strokes: written.strokes, formulas: written.guesses) { [weak map] in
            map?.map[id]?.writing(part) != nil
        } onPick: { [weak self] tex in
            if ReaderSettings.learns { try? LearnedStore.shared.learn(from: line.corrected(tex)) }
            Task { await self?.set(row.map { $0.id == line.id ? $0.corrected(tex) : $0 }, for: part, in: id) }
        } onNone: { [weak self] in
            Task { await self?.giveBack(part, in: id) }
        })
    }

    /// The same for what someone wrote beside a formula. It is still ink.
    private func askBeside(_ part: UUID, _ row: [ReadLine], _ strokes: [PKStroke], in id: UUID, _ reader: WritingReader) {
        guard let line = Self.asked(in: row) else { return }
        let formulas = line.guesses(among: reader.formulas), marks = Set(strokes.map(Mark.init))
        model?.questions.ask(FormulaQuestions.Question(strokes: strokes, formulas: formulas) { [weak self] in
            self?.map.map { marks.isSubset(of: $0.ink.map(Mark.init)) } == true
        } onPick: { [weak self] tex in
            if ReaderSettings.learns { try? LearnedStore.shared.learn(from: line.corrected(tex)) }
            Task { await self?.add(tex, strokes, to: part, in: id) }
        })
    }

    /// A formula with more at its end.
    private func add(_ tex: String, _ strokes: [PKStroke], to part: UUID, in id: UUID) async {
        isAwake = true
        guard let folder = model?.folder, case .formula(let old, _)? = map?.map[id]?.parts.first(where: { $0.id == part })?.content,
              let picture = await pictures.picture(of: old + " " + tex) else { return }
        await penIsUp()
        let marks = Set(strokes.map(Mark.init))
        guard let map, marks.isSubset(of: map.ink.map(Mark.init)), let now = map.map[id]?.parts.first(where: { $0.id == part }),
              case .formula(old, _) = now.content,
              let new = try? MapPart.formula(old + " " + tex, picture, id: part, written: now.adding(strokes, isBeside: true, in: folder), in: folder) else { return }
        turned.formUnion(marks)
        unclear.subtract(marks)
        map.turn(strokes, left: Self.without(marks)) { map in
            map.change(id) { box in
                if let place = box.parts.firstIndex(where: { $0.id == part }) { box.parts[place] = new }
            }
        }
    }

    /// None of the formulas: the writing is ink on the paper again, so the pen
    /// and the eraser can go on with it. With something below it, it keeps its
    /// place in the box.
    private func giveBack(_ part: UUID, in id: UUID) async {
        await penIsUp()
        // With something below it, it keeps its place in the box.
        if let last = map?.map[id]?.parts.last, last.id != part {
            reopen(part, in: id)
            return
        }
        guard let map, let model, let box = map.map[id], box.parts.last?.id == part, let rect = map.plan.rects[id],
              let ink = map.artist.boxes[id]?.handwriting(of: part, corner: rect.origin, in: model.folder) else { return }
        turned.formUnion(ink.map(Mark.init))
        map.change(ink: { $0 + ink }) { map in
            map.change(id) { $0.parts.removeLast() }
            Self.keep(id, at: rect.size, on: &map)
        }
    }

    /// With ink in it the box stays as large as it is.
    private static func keep(_ id: UUID, at size: CGSize, on map: inout MindMap) {
        map.change(id) {
            $0.room = size
            $0.staysWritten = true
        }
    }

    // MARK: My own writing of a part, to change it

    /// What was made from writing, at a point of the map.
    func written(at point: CGPoint) -> (part: UUID, box: UUID)? {
        guard let map, !map.isFixed, model?.mode == .write, let id = map.plan.box(at: point), let rect = map.plan.rects[id] else { return nil }
        return map.artist.boxes[id]?.written(at: CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)).map { ($0, id) }
    }

    /// Its writing is ink on the paper again, as large as it was written. The
    /// part keeps its place in the box, and is made anew when the pen rests.
    @discardableResult
    func reopen(_ part: UUID, in id: UUID) -> Bool {
        guard let map, let model, let ink = map.map[id]?.parts.first(where: { $0.id == part })?.handwriting(in: model.folder), !ink.strokes.isEmpty,
              map.artist.boxes[id]?.place(of: part) != nil else { return false }
        let area = ink.bounds
        map.change { $0.change(id) { box in
            if let place = box.parts.firstIndex(where: { $0.id == part }) { box.parts[place].open = area.size }
        } }
        guard let rect = map.plan.rects[id], let place = map.artist.boxes[id]?.place(of: part) else { return false }
        let move = CGAffineTransform(translationX: rect.minX + place.minX - area.minX, y: rect.minY + place.minY - area.minY)
        let strokes = ink.transformed(using: move).strokes, marks = Set(strokes.map(Mark.init))
        turned.subtract(marks)
        unclear.subtract(marks)
        open.append(Open(
            part: part, box: id, marks: marks, shapes: Shape.all(strokes), letter: Self.letter(of: strokes), since: .now
        ))
        isAwake = true
        map.change(ink: { $0 + strokes }, isStep: false) { _ in }
        return true
    }

    private static func letter(of strokes: [PKStroke]) -> CGFloat {
        min(max(InkLines.letterHeight(of: InkStroke.strokes(of: strokes).map(\.bounds)), 14), 60)
    }

    /// "Undo" took back what was made of it.
    private func openWhatCameBack(_ paper: Paper, on map: MapModel) {
        for box in map.map.boxes {
            for part in box.parts where part.open != nil && !open.contains(where: { $0.part == part.id }) {
                guard let old = closed[part.id] else { continue }
                turned.subtract(old.marks)
                open.append(Open(
                    part: part.id, box: box.id, marks: old.marks, shapes: old.shapes,
                    letter: Self.letter(of: paper.lines.filter { old.marks.contains($0.mark) }.map(\.stroke)), since: seen, isBack: true
                ))
            }
        }
    }

    /// Those that were open when the map was closed.
    private func findOpen(on map: MapModel) {
        guard let model else { return }
        for box in map.map.boxes {
            for part in box.parts where part.open != nil && !open.contains(where: { $0.part == part.id }) {
                let strokes = part.handwriting(in: model.folder)?.strokes ?? []
                open.append(Open(
                    part: part.id, box: box.id, marks: Set(strokes.map(Mark.init)), shapes: Shape.all(strokes), letter: Self.letter(of: strokes), since: .distantPast
                ))
            }
        }
        guard !open.isEmpty else { return }
        isAwake = true
        turnOpen(all: true)
    }

    /// The writing as it is now, with everything that was added to it.
    private func ink(of one: Open, on map: MapModel) -> [PKStroke] {
        guard let rect = map.plan.rects[one.box], let place = map.artist.boxes[one.box]?.place(of: one.part) else { return [] }
        let all = map.ink.filter { $0.ink.inkType != .marker }
        var own = Set(all.indices.filter { one.marks.contains(Mark(all[$0])) })
        let new = all.indices.filter { !own.contains($0) && all[$0].path.creationDate >= one.since }
        let area = own.map { all[$0].renderBounds }.reduce(place.offsetBy(dx: rect.minX, dy: rect.minY)) { $0.union($1) }
        own.formUnion(LateInk.around(area, letter: one.letter, new.map { all[$0].renderBounds }).map { new[$0] })
        return own.sorted().map { all[$0] }
    }

    /// - Parameter all: also what someone may still think about.
    private func turnOpen(all: Bool = false) {
        guard let map, !open.isEmpty else { return }
        // "Undo" can have closed one, or taken away its box.
        open.removeAll { one in map.map[one.box]?.parts.first { $0.id == one.part }?.open == nil }
        let last = map.ink.max { $0.path.creationDate < $1.path.creationDate }
        for one in open {
            let strokes = ink(of: one, on: map)
            if Shape.all(strokes) == one.shapes {
                // Only looked at, and then someone did something else.
                if !one.isBack, all || lastWriting > one.since { close(one, on: map) }
            } else {
                let isElsewhere = last.map { last in last.path.creationDate > one.since && !strokes.contains { Mark($0) == Mark(last) } } == true
                queue = Task(priority: .utility) { [weak self, before = queue] in
                    await before?.value
                    await self?.read(one, isEnd: all || isElsewhere)
                }
            }
        }
    }

    /// The map is closed. What nobody changed is type again, and the rest is
    /// read the next time.
    func putAway() {
        guard let map else { return }
        for one in open where !one.isBack && Shape.all(ink(of: one, on: map)) == one.shapes { close(one, on: map) }
    }

    /// As it was before, without a step to take back.
    private func close(_ one: Open, on map: MapModel) {
        let marks = Set(ink(of: one, on: map).map(Mark.init))
        open.removeAll { $0.part == one.part }
        turned.formUnion(marks)
        map.change(ink: Self.without(marks), isStep: false) { $0.change(one.box) { box in
            if let place = box.parts.firstIndex(where: { $0.id == one.part }) { box.parts[place].open = nil }
        } }
    }

    private func read(_ one: Open, isEnd: Bool) async {
        await penIsUp()
        guard let map, let model, open.contains(where: { $0.part == one.part }) else { return }
        let strokes = ink(of: one, on: map), shapes = Shape.all(strokes), marks = Set(strokes.map(Mark.init))
        guard !strokes.isEmpty else {
            // All of it is rubbed out.
            open.removeAll { $0.part == one.part }
            closed[one.part] = (one.marks, [])
            return map.change { $0.change(one.box) { box in box.parts.removeAll { $0.id == one.part } } }
        }
        reading.insert(one.box)
        defer { reading.remove(one.box) }
        let folder = model.folder, reader = WritingReader(), isWord = KnownWords.check()
        let found = await Self.lines(in: strokes, reader), lines = WrittenText.lines(of: found.lines, isWord: isWord)
        var made: [MapWritten] = []
        for line in lines {
            made.append(await MapWritten(line, strokes: line.lines.flatMap { found.strokes[$0] }, pictures: pictures, folder: folder))
            if line.isUnsure { made[made.count - 1].guesses = Self.asked(in: line.lines.map { found.lines[$0] })?.guesses(among: reader.formulas) ?? [] }
        }
        await model.tools.rests()
        guard let now = self.map, self.model != nil, open.contains(where: { $0.part == one.part }) else { return }
        // Someone wrote on. Then this comes again when the pen rests.
        guard Shape.all(ink(of: one, on: now)) == shapes else { return rest() }
        // "V(s) =" is not done. It waits until the pen goes elsewhere.
        if !isEnd, found.lines.contains(where: \.isUnfinished) { return }
        var new = MapBox(title: "")
        do {
            if made.isEmpty { new.parts = [try MapPart(PKDrawing(strokes: strokes), in: folder)] } else {
                try new.add(made, isBeside: false, goesOn: false, isWord: isWord, in: folder)
            }
        } catch {
            // The disk is full, for example. The writing stays then.
            return
        }
        // It is the same part as before, unless it is still a question.
        if var first = new.parts.first, new.writing(first.id) == nil {
            first = MapPart(id: one.part, first.content, size: first.size, written: first.written)
            new.parts[0] = first
        }
        open.removeAll { $0.part == one.part }
        closed[one.part] = (marks, shapes)
        turned.formUnion(marks)
        let room = drawn.removeValue(forKey: one.box)
        now.turn(strokes, left: Self.without(marks)) { $0.change(one.box) { box in
            guard let place = box.parts.firstIndex(where: { $0.id == one.part }) else { return }
            box.parts.replaceSubrange(place...place, with: new.parts)
            if let room { box.room = room == .zero ? nil : room }
        } }
        for (written, line) in zip(made, lines) where !written.guesses.isEmpty {
            ask(about: written, line.lines.map { found.lines[$0] }, in: one.box, of: now)
        }
    }

    // MARK: The eraser

    /// What it touched in the boxes goes: words, formulas, and lines of the
    /// pen that a box had taken in. Without any of that it means an empty box,
    /// or a line between two of them.
    /// - Parameter isDone: it took something else already.
    /// - Returns: whether something is gone.
    func rubOut(_ rubber: Rubber, isDone: Bool) -> Bool {
        guard let map, let model, !map.isFixed else { return false }
        let rubber = rubber.narrow(at: scale), plan = map.plan
        var isDone = isDone
        var new: [MapBox] = [], back: [PKStroke] = [], kept: Set<UUID> = [], opens: [(part: UUID, box: UUID)] = []
        for (id, rect) in plan.rects where rect.intersects(rubber.bounds) {
            guard let box = map.map[id], let left = map.artist.boxes[id]?.left(of: box, rubber, corner: rect.origin, in: model.folder) else { continue }
            opens += left.open.map { ($0, id) }
            guard left.box != box else { continue }
            new.append(left.box)
            back += left.ink
            if !left.ink.isEmpty { kept.insert(id) }
        }
        guard new.isEmpty else {
            turned.formUnion(back.map(Mark.init))
            // A box that only the writing had made goes with it.
            let gone = Set(new.filter { !kept.contains($0.id) && $0.isBare && $0.room == nil && isAlone($0.id, on: map) }.map(\.id))
            map.change(ink: back.isEmpty ? nil : { $0 + back }) { map in
                for box in new { map.change(box.id) { $0 = box } }
                for id in kept { if let rect = plan.rects[id] { Self.keep(id, at: rect.size, on: &map) } }
                if !gone.isEmpty { map.remove(gone) }
            }
            for one in opens { reopen(one.part, in: one.box) }
            return true
        }
        for one in opens where reopen(one.part, in: one.box) { isDone = true }
        guard opens.isEmpty else { return true }
        guard !isDone else { return false }
        let empty = empty(on: map, Paper(map, adopted)).first { id in isAlone(id, on: map) && plan.rects[id].map(rubber.touches) == true }
        if let empty {
            map.takeOff([empty])
            return true
        }
        let words = map.map.words(on: plan).filter { rubber.touches($0.value) }.keys
        guard words.isEmpty else {
            map.change { for id in words { $0.name(line: id, nil) } }
            return true
        }
        let curves = Set(plan.curves.filter { _, curve in rubber.touches((0...60).map { curve.point(at: CGFloat($0) / 60) }) }.keys)
        let above = curves.isEmpty ? Set(plan.branches.filter { rubber.crosses($0.points) }.map(\.child)) : []
        guard !curves.isEmpty || !above.isEmpty else { return false }
        map.change {
            if !above.isEmpty, $0.isTidy { $0.keepPlaces(plan) }
            for id in above { $0.cut(above: id) }
            $0.lines.removeAll { curves.contains($0.id) }
        }
        return true
    }

    /// Nothing hangs on it, and it is not what the map is about.
    private func isAlone(_ id: UUID, on map: MapModel) -> Bool { id != map.map.middle.id && map.map.branch(of: id).count == 1 }

    /// A row that is clear now takes the place of its handwriting.
    private func set(_ row: [ReadLine], for part: UUID, in id: UUID) async {
        isAwake = true
        guard let folder = model?.folder, let line = WrittenText.lines(of: row, isWord: KnownWords.check()).first else { return }
        let made = await MapWritten(line, strokes: [], pictures: pictures, folder: folder)
        await penIsUp()
        guard let map, let file = map.map[id]?.writing(part), let new = try? made.part(part, written: file, in: folder) else { return }
        map.change { map in
            map.change(id) { box in
                if let place = box.parts.firstIndex(where: { $0.id == part }) { box.parts[place] = new }
            }
        }
    }

    /// The lines with what was forgotten in them, as far as they are clear.
    private func longer(_ late: [Late], _ reader: WritingReader, _ isWord: (String) -> Bool, _ folder: WritingFolder) async -> [(part: MapPart, strokes: [PKStroke])] {
        var found: [(part: MapPart, strokes: [PKStroke])] = []
        for one in late {
            guard let old = one.part.ink(in: folder), let ink = LateInk.joined(one.strokes, to: old, shownIn: one.place) else { continue }
            let read: [ReadLine]
            if case .formula = one.part.content {
                read = [try? await reader.read(ReadLine(strokes: InkStroke.strokes(of: ink)), as: .formula)].compactMap(\.self)
            } else {
                read = await reader.read(InkStroke.strokes(of: ink))
            }
            let rows = WrittenText.lines(of: read, isWord: isWord)
            guard rows.count == 1, read.allSatisfy({ !$0.isUnsure && !$0.missesInk }) else { continue }
            let made = await MapWritten(rows[0], strokes: ink, pictures: pictures, folder: folder)
            // Someone can have changed the line since then.
            guard let new = try? made.part(one.part.id, written: MapWritten.file(ink, in: folder), in: folder), new.isLonger(than: one.part) else { continue }
            found.append((new, one.strokes))
        }
        return found
    }

    private func put(_ name: String?, _ made: [MapWritten], _ longer: [(part: MapPart, strokes: [PKStroke])], _ job: Job, in id: UUID, on map: MapModel, _ folder: WritingFolder) {
        guard var box = map.map[id] else { return }
        var used = job.strokes
        do {
            if let name {
                box.title = job.title.isEmpty ? name : job.title + " " + name
                box.written = try MapWritten.file(job.name, in: folder)
            } else if !job.name.isEmpty {
                // No words, such as a drawing: it is content then.
                let part = try MapPart(PKDrawing(strokes: job.name), in: folder)
                box.parts.insert(part, at: 0)
            }
            let isFull = tails[id].map { $0.isFull && $0.part == box.parts.last?.id } == true
            try box.add(made, isBeside: job.isBeside, goesOn: isFull, isWord: KnownWords.check(), in: folder)
        } catch {
            // The disk is full, for example. The writing stays then.
            used = []
        }
        for one in longer {
            guard let place = box.parts.firstIndex(where: { $0.id == one.part.id }) else { continue }
            box.parts[place] = one.part
            used += one.strokes
        }
        guard !used.isEmpty else { return }
        if let room = drawn.removeValue(forKey: id) { box.room = room == .zero ? nil : room }
        box.staysWritten = nil
        let marks = Set(used.map(Mark.init))
        turned.formUnion(marks)
        map.turn(used, left: Self.without(marks)) { $0.change(id) { $0 = box } }
        tails[id] = box.parts.last.flatMap { part in made.last.map { Tail(part: part.id, isFull: $0.isFull(in: job.room)) } }
    }

    /// `nil` without anything that can be a name.
    private static func name(in strokes: [PKStroke], _ reader: WritingReader) async -> String? {
        guard !strokes.isEmpty else { return nil }
        var words: [String] = []
        for line in await reader.read(InkStroke.strokes(of: strokes)) {
            if let plain = line.isUnsure ? nil : line.plain {
                words.append(plain)
            } else if let other = try? await reader.read(line, as: .words) {
                words.append(other.words)
            }
        }
        let name = words.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.contains { $0.isLetter || $0.isNumber } ? name : nil
    }

    /// What was read, with the lines of the pen for each part of it.
    private static func lines(in strokes: [PKStroke], _ reader: WritingReader) async -> (lines: [ReadLine], strokes: [[PKStroke]]) {
        guard !strokes.isEmpty else { return ([], []) }
        var origin: [InkStroke: Int] = [:]
        for (number, stroke) in strokes.enumerated() { for ink in InkStroke.strokes(of: stroke) { origin[ink] = number } }
        let lines = await reader.read(InkStroke.strokes(of: strokes))
        return (lines, lines.map { line in Set(line.strokes.compactMap { origin[$0] }).sorted().map { strokes[$0] } })
    }

    /// Paper that changes would drop the line under the pen, so it waits for a
    /// moment without one.
    private func penIsUp() async {
        while !Task.isCancelled, model?.tools.isWriting == true || model?.tools.isHeld == true || Date.now.timeIntervalSince(lastTouch) < Self.still {
            try? await Task.sleep(for: .milliseconds(60))
        }
    }
}

private extension CGRect {
    /// A straight line has an empty rectangle, and `union` would forget it.
    func around(_ other: CGRect) -> CGRect {
        let left = Swift.min(minX, other.minX), top = Swift.min(minY, other.minY)
        return CGRect(x: left, y: top, width: Swift.max(maxX, other.maxX) - left, height: Swift.max(maxY, other.maxY) - top)
    }
}
