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
/// between two boxes connects them, and what is written in a box turns into
/// type once the pen goes elsewhere.
@Observable @MainActor
final class MapPenModel {
    enum Keys {
        static let draws = "map.pen.draws"
        static let types = "map.pen.types"
        static let knows = "map.pen.knows"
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
        }

        let lines: [Line]
        private let inside: [UUID: [Int]]

        @MainActor
        init(_ map: MapModel) {
            let boxes = Boxes(map)
            lines = map.ink.map { stroke in
                let rect = stroke.renderBounds
                return Line(stroke: stroke, mark: Mark(stroke), rect: rect, owner: boxes.owner(of: rect))
            }
            inside = Dictionary(grouping: lines.indices.filter { [lines] in lines[$0].owner != nil }) { [lines] in lines[$0].owner ?? UUID() }
        }

        /// What was written in a box, without the highlighter.
        func ink(in id: UUID) -> [Line] { (inside[id] ?? []).map { lines[$0] }.filter { $0.stroke.ink.inkType != .marker } }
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

    /// The one that someone writes in.
    @ObservationIgnored private var active: UUID?
    @ObservationIgnored private var seen = Date.now
    @ObservationIgnored private var lastTouch = Date.distantPast
    @ObservationIgnored private let start = Date.now
    @ObservationIgnored private var recent: [Recent] = []
    @ObservationIgnored private var lastLine: (end: CGPoint, time: Date)?
    /// When the last line was more than a dot.
    @ObservationIgnored private var lastWriting = Date.distantPast
    @ObservationIgnored private var tapping: Task<Void, Never>?
    /// When a finger touched something else.
    @ObservationIgnored private var left = Date.distantPast
    /// Turned into type once. When they are back, someone wants them so.
    @ObservationIgnored private var turned: Set<Mark> = []
    /// Someone wants their writing as type, whatever is set.
    @ObservationIgnored private var asked: Set<UUID> = []
    /// Before the writing in them asked for more room.
    @ObservationIgnored private var drawn: [UUID: CGSize] = [:]
    @ObservationIgnored private var tails: [UUID: Tail] = [:]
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
        guard let before = active else { return }
        active = nil
        turn([before])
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
        var paper = Paper(map)
        noteWhatCameBack(paper)
        guard model?.mode == .write else { return }
        let fresh = paper.lines.filter { $0.mark.time > seen }.sorted { $0.mark.time < $1.mark.time }
        guard let last = fresh.last else { return rest() }
        tapping?.cancel()
        seen = last.mark.time
        if draws, onTap != nil, fresh.count == 1, isDot(last) {
            // A finger that draws leaves a dot too, but its tap was heard.
            let isHeard = Date.now.timeIntervalSince(left) < 0.7
            if isHeard { remove(last) } else if isAlone(last, on: paper) { tap(last) }
            if isHeard || isAlone(last, on: paper) { return rest() }
        }
        lastWriting = last.mark.time
        model?.questions.penMoves()
        // Whoever draws on is done with the boxes they chose.
        if map.hasBar || map.connecting != nil || map.naming != nil { map.stopChoosing() }
        var written: [Paper.Line] = []
        for line in fresh where line.stroke.ink.inkType != .marker {
            if draws, take(line, on: paper) { paper = Paper(map) } else { written.append(line) }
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
            ($0.room != nil || $0.isTopic) && $0.title.isEmpty && $0.parts.isEmpty && $0.cards.isEmpty && $0.slide == nil && $0.inside == nil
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
            let owner = Boxes(map).owner(of: rect) ?? active.flatMap { isNear(rect, $0, on: map) ? $0 : nil }
            go(to: owner)
            if let owner { makeRoom(for: rect, in: owner, on: map) }
        }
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
        map.change(ink: nil, isStep: false) { $0.makeRoom(for: more, in: id, box) }
    }

    // MARK: When

    private func rest() {
        guard types else { return }
        pause?.cancel()
        pause = Task { [weak self] in
            guard let tools = self?.model?.tools, await tools.rests() else { return }
            self?.model?.questions.penRests()
            self?.turnAll(but: self?.active)
            guard self?.active != nil else { return }
            // Someone may only think, and the box would move under the pen.
            guard await tools.rests(share: Self.think) else { return }
            self?.turnAll()
        }
    }

    /// The pen is put away, so everything that waits is finished.
    func finish() {
        active = nil
        guard types else { return }
        turnAll()
    }

    /// What was left as it was written when the map was closed.
    func opened() {
        guard let map, types, !map.isFixed else { return }
        let paper = Paper(map)
        guard map.map.boxes.contains(where: { !written(in: $0.id, on: map, paper).isEmpty }) else { return }
        isAwake = true
        turnAll()
    }

    func hasWriting(in id: UUID) -> Bool { map.map { !Paper($0).ink(in: id).isEmpty } ?? false }

    /// Also a box whose writing someone wanted to keep.
    func turnIntoType(_ id: UUID) {
        guard let map else { return }
        isAwake = true
        asked.insert(id)
        turned.subtract(Paper(map).ink(in: id).map(\.mark))
        turn([id])
    }

    private func turnAll(but kept: UUID? = nil) {
        guard let map else { return }
        let paper = Paper(map)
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
        let all = paper.ink(in: id)
        guard !all.isEmpty, let box = map.map[id] else { return [] }
        if asked.contains(id) { return all.map(\.stroke) }
        let new = all.filter { $0.mark.time > start && !turned.contains($0.mark) }
        // With something new in it the box is read again as a whole.
        let isDrawn = box.room != nil || box.isTopic
        guard !new.isEmpty || (isDrawn && box.staysWritten != true && !all.contains { turned.contains($0.mark) }) else { return [] }
        return (isDrawn ? all : new).map(\.stroke)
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
        let strokes = written(in: id, on: map, Paper(map))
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
            name: all(sorted.name), content: all(sorted.beside + sorted.content), isBeside: !sorted.beside.isEmpty, title: box.title, strokes: all(sorted.all),
            all: Set(strokes.map(Mark.init)), room: (rect.minX + MapBoxDrawing.side)...(rect.maxX - MapBoxDrawing.side), corner: rect.origin, late: late
        )
    }

    // MARK: Into type

    private func turn(_ id: UUID) async {
        let isAsked = asked.contains(id)
        await penIsUp()
        // Someone wrote on. Then this comes again when the pen rests.
        guard isAsked || active != id || model?.tools.isResting == true else { return }
        guard let map, let model, let job = job(for: id, on: map) else { return }
        reading.insert(id)
        defer { reading.remove(id) }
        let folder = model.folder, reader = WritingReader(), isWord = KnownWords.check()
        let name = await Self.name(in: job.name, reader)
        let found = await Self.lines(in: job.content, reader)
        var lines = WrittenText.lines(of: found.lines, room: job.room, isWord: isWord), made: [MapWritten] = [], hasBefore = false
        // The end of a formula that was turned into type too early.
        if job.isBeside, let tex = lines.first?.formula, lines.first?.isUnsure == false, case .formula(let old, _)? = map.map[id]?.parts.last?.content {
            lines[0].pieces = [.formula(old + " " + tex)]
            hasBefore = true
        }
        for line in lines {
            made.append(await MapWritten(line, strokes: line.lines.flatMap { found.strokes[$0] }, pictures: pictures, folder: folder))
            if line.isUnsure { made[made.count - 1].guesses = Self.asked(in: line.lines.map { found.lines[$0] })?.guesses(among: reader.formulas) ?? [] }
        }
        if hasBefore { made[0].hasBefore = true }
        let longer = await longer(job.late, reader, isWord, folder)
        // Nothing on the map moves while someone writes on it.
        if isAsked { await penIsUp() } else { await model.tools.rests() }
        // Meanwhile someone can have written more, rubbed it out or closed it.
        guard let now = self.map, self.model != nil, now.plan.rects[id] != nil else { return }
        let used = job.name + job.content
        guard Set(written(in: id, on: now, Paper(now)).map(Mark.init)) == job.all, now.map[id]?.title == job.title else { return rest() }
        // "V(s) =" is not done. It waits until the pen goes elsewhere.
        if !isAsked, active == id, found.lines.contains(where: \.isUnfinished) { return }
        // What could not be read would be the same the next time.
        turned.formUnion(job.late.flatMap(\.strokes).map(Mark.init))
        guard name != nil || !made.isEmpty || !longer.isEmpty else {
            turned.formUnion(used.map(Mark.init))
            return
        }
        put(name, made, longer, job, in: id, on: now, folder)
        for (written, line) in zip(made, lines) where !written.guesses.isEmpty {
            ask(about: written, line.lines.map { found.lines[$0] }, in: id, of: now)
        }
    }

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
        })
    }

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
        while !Task.isCancelled, model?.tools.isWriting == true || Date.now.timeIntervalSince(lastTouch) < Self.still {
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
