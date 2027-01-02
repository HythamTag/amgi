//
//  LiveType.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting
import PencilKit

/// Turns writing into type once the pen rests. Nothing changes while someone
/// writes: every line of the pen starts the wait again. What is not clear or
/// not finished stays as it was written.
@MainActor
final class LiveType {
    static let key = ReaderSettings.Keys.whileWriting

    /// One row of new writing.
    struct Row {
        var strokes: [PKStroke]
        /// The pen was there last, so more of it may come.
        var isNewest = false
        /// Something small beside words that are type already, such as a
        /// square that was forgotten.
        var item: PageItem?
        /// It goes on behind them, in the same line.
        var isBehind = false
        /// It is the writing of words that someone changes.
        var open: UUID?

        var marks: Set<PKStroke.Mark> { Set(strokes.map(\.mark)) }
        /// Someone looks at how it is read.
        var isLooked: Bool { isNewest || open != nil }
    }

    /// Typed words with their own writing on the paper, to change it.
    private struct Open {
        let item: PageItem
        let key: InkKey
        /// When its lines were written, and how they look.
        let times: Set<Int>
        let shapes: [Shape]
        let area: CGRect
        let letter: CGFloat
        let since = Date.now
        /// What could not be read, so it is not tried twice.
        var tried: Set<PKStroke.Mark> = []
    }

    /// A line of the pen wherever it lies. With a piece rubbed out of it, it is
    /// another one.
    private struct Shape: Hashable {
        let time: Int, points: Int, width: Int, height: Int

        init(_ stroke: PKStroke) {
            time = LiveType.time(of: stroke)
            points = stroke.path.count
            width = Int(stroke.renderBounds.width.rounded())
            height = Int(stroke.renderBounds.height.rounded())
        }
    }

    /// Read, and ready for the page.
    private struct Ready {
        var row: Row
        var page: Int
        var maker: TypeMakerModel
        var text: TypedText
        /// All of the ink that became these words.
        var writing: [PKStroke]
    }

    /// Draws the formulas. It has to be on screen for that.
    let pictures = FormulaPage()

    private weak var model: DocumentModel?
    /// New writing becomes type by itself. Without this only what someone
    /// changes does.
    var turnsNew: Bool {
        didSet { if turnsNew, !oldValue { start = .now } }
    }
    /// Older writing is never touched.
    private var start = Date.now
    private var open: [Open] = [] {
        didSet { model?.openWriting = open.map { DocumentModel.Spot(page: $0.item.page, rect: $0.area.insetBy(dx: -8, dy: -8)) } }
    }
    private var lastLine = Date.distantPast
    /// By the time they were written: rows that were looked at once.
    private var seen: Set<Int> = []
    /// Those that are type now. When they are back, someone wants them so.
    private var turned: Set<Int> = []
    private var pages: Set<Int> = []
    private var size: Double?
    private var work: Task<Void, Never>?
    /// Strokes that a manual sheet, a lasso or another hand is using. They are
    /// left alone until it lets go.
    private var held: Set<PKStroke.Mark> = []
    private var deferredPages: Set<Int> = []
    private var needsResume = false
    private var retry: Task<Void, Never>?
    /// What was read before the pen came down again. Rows that did not change
    /// are not read twice.
    private var known: [Set<PKStroke.Mark>: TypeMakerModel] = [:]
    /// The words as they came onto the page. Someone can change them, and then
    /// they are not read again.
    private var made: [UUID: TypedText] = [:]

    init(model: DocumentModel, turnsNew: Bool = true) {
        self.model = model
        self.turnsNew = turnsNew
    }

    // MARK: Kept for another hand

    /// Selected writing must stay handwriting until the sheet that reads it is
    /// done, or the selection would lose lines that this turned into type.
    func hold(_ strokes: [PKStroke], on page: Int) {
        let marks = strokes.map(\.mark)
        guard !marks.isEmpty else { return }
        held.formUnion(marks)
    }

    func release(_ strokes: [PKStroke]) {
        for stroke in strokes { held.remove(stroke.mark) }
        guard held.isEmpty else { return }
        let pagesToTry = deferredPages
        deferredPages = []
        guard turnsNew, !pagesToTry.isEmpty else { return }
        pages.formUnion(pagesToTry)
        scheduleRetry()
    }

    /// Someone chose "Keep Both", so these handwritten strokes stay as they are.
    func markKept(_ strokes: [PKStroke]) {
        seen.formUnion(strokes.map(Self.time))
    }

    /// Selection, looping, or typing ended; run any deferred pass once without polling.
    func resumeIfNeeded() {
        guard needsResume, let model, model.picked == nil, !model.isLooping, model.typing == nil else { return }
        needsResume = false
        guard !pages.isEmpty || !open.isEmpty else { return }
        scheduleRetry()
    }

    /// It is in a frame or on its way into a sheet, so it is not type yet.
    private func isBlocked(_ row: Row, on page: Int, in model: DocumentModel) -> Bool {
        if !held.isEmpty, row.strokes.contains(where: { held.contains($0.mark) }) { return true }
        if let picked = model.picked, picked.page == page {
            return row.strokes.contains { picked.ink.contains($0) }
        }
        return false
    }

    private func scheduleRetry() {
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let self else { return }
            self.retry = nil
            guard let model = self.model, model.picked == nil, !model.isLooping, model.typing == nil else {
                self.needsResume = true
                return
            }
            guard !self.pages.isEmpty || !self.open.isEmpty else { return }
            self.work?.cancel()
            self.work = Task { [weak self] in await self?.turn(newest: nil) }
        }
    }

    // MARK: Words that someone changes

    func open(_ item: PageItem, _ writing: PKDrawing) {
        guard let model else { return }
        let ink = InkStroke.strokes(of: writing.strokes).map(\.bounds)
        open.append(Open(
            item: item, key: model.key(of: item.page), times: Set(writing.strokes.map(Self.time)), shapes: Self.shapes(of: writing.strokes),
            area: writing.bounds, letter: min(max(InkLines.letterHeight(of: ink), 14), 60)
        ))
        // It will be read soon, so its row is new again.
        turned.subtract(writing.strokes.map(Self.time))
    }

    /// Someone touches something else: what was only looked at is type again.
    /// - Parameter isClosing: the page goes away, so nothing is read any more.
    func leave(isClosing: Bool = false) {
        guard !open.isEmpty else { return }
        for one in open where !isChanged(one) { close(one) }
        guard !isClosing, !open.isEmpty else { return }
        // Now also "V(s) =", which waits for more.
        pages.formUnion(open.map(\.item.page))
        retry?.cancel()
        retry = nil
        work?.cancel()
        work = Task { [weak self] in await self?.turn(newest: nil) }
    }

    /// After "Undo" the words can be there again without that.
    func itemsChanged() {
        guard !open.isEmpty, let model else { return }
        open.removeAll { model.item($0.item.id) != nil }
    }

    private static func shapes(of strokes: [PKStroke]) -> [Shape] { strokes.map(Shape.init).sorted { ($0.time, $0.width, $0.height) < ($1.time, $1.width, $1.height) } }

    private func isChanged(_ one: Open) -> Bool { Self.shapes(of: ink(of: one)) != one.shapes }

    /// The writing as it is now, with everything that was added to it.
    private func ink(of one: Open) -> [PKStroke] {
        guard let model else { return [] }
        let all = model.drawing(for: one.key).strokes.filter { $0.ink.inkType != .marker }
        var own = Set(all.indices.filter { Self.has(Self.time(of: all[$0]), in: one.times) })
        let new = all.indices.filter { !own.contains($0) && all[$0].path.creationDate >= one.since }
        let area = own.isEmpty ? one.area : one.area.union(own.map { all[$0].renderBounds }.reduce(CGRect.null) { $0.union($1) })
        own.formUnion(LateInk.around(area, letter: one.letter, new.map { all[$0].renderBounds }).map { new[$0] })
        return own.sorted().map { all[$0] }
    }

    /// As it was before, without a step to take back.
    private func close(_ one: Open) {
        open.removeAll { $0.item.id == one.item.id }
        guard let model, model.item(one.item.id) == nil else { return }
        let gone = Set(ink(of: one).map(\.mark))
        turned.formUnion(one.times)
        model.set(
            PKDrawing(strokes: model.drawing(for: one.key).strokes.filter { !gone.contains($0.mark) }), items: model.items(on: one.item.page) + [one.item],
            on: one.key, isStep: false
        )
    }

    // MARK: When the pen rests

    /// After each line of the pen.
    func wrote(on page: Int) {
        lastLine = .now
        guard turnsNew || !open.isEmpty else { return }
        pages.insert(page)
        model?.questions.penMoves()
        retry?.cancel()
        retry = nil
        work?.cancel()
        work = Task { [weak self] in await self?.turn(newest: page) }
    }

    /// Someone chose a sign in the small preview.
    func signChanged(on page: Int) {
        pages.insert(page)
        retry?.cancel()
        retry = nil
        work?.cancel()
        work = Task { [weak self] in await self?.turn(newest: page) }
    }

    func acceptPreview(on page: Int, marks: Set<PKStroke.Mark>) {
        guard rows(on: page, isNewest: true).contains(where: { $0.marks == marks }) else { return }
        pages.insert(page)
        retry?.cancel()
        retry = nil
        work?.cancel()
        work = Task { [weak self] in await self?.turn(newest: page, accepting: marks) }
    }

    /// Somebody on the network is only asked when the pen has rested long
    /// enough. Until then someone sees what this iPad reads.
    private func lookAhead(on page: Int) async {
        guard let model, let row = rows(on: page, isNewest: true).last(where: \.isLooked) else { return }
        var reader = WritingReader()
        reader.settings.place = .device
        let (writing, item) = writing(of: row, in: model)
        let maker = TypeMakerModel(strokes: writing, page: page, isDark: false, reader: reader)
        await maker.read()
        maker.take(model.preview.fixes)
        guard !Task.isCancelled else { return }
        await show(maker, row, item, on: page)
    }

    /// Beside a slide there are arrows and sketches too. Nobody wants to be
    /// asked about them.
    private func show(_ maker: TypeMakerModel, _ row: Row, _ item: PageItem?, on page: Int) async {
        let signs = maker.lines.filter { $0.kind == .formula }.flatMap(\.signs).filter(\.isVisible)
        let isWriting = row.open != nil || signs.count > 3 && signs.count(where: \.isUnsure) * 5 <= signs.count
        await model?.preview.show(maker.lines, marks: row.marks, area: Self.area(of: row, item), on: page, with: pictures, isWriting: isWriting)
    }

    private static func area(of row: Row, _ item: PageItem?) -> CGRect {
        row.strokes.reduce(item?.rect ?? .null) { $0.union($1.renderBounds) }
    }

    private func turn(newest: Int?, accepting: Set<PKStroke.Mark>? = nil) async {
        guard let tools = model?.tools else { return }
        if accepting == nil {
            if let newest, model?.preview.isOn == true, ReaderSettings.early >= 1 {
                guard await tools.rests(share: WritingPreview.start) else { return }
                await lookAhead(on: newest)
            }
            guard await tools.rests(share: ReaderSettings.early) else { return }
        } else if tools.isWriting {
            return
        }
        if let model, model.picked != nil || model.isLooping || model.typing != nil {
            // Someone is choosing or typing; wait until that ends instead of polling.
            if !pages.isEmpty || !open.isEmpty { needsResume = true }
            return
        }
        needsResume = false
        var ready: [Ready] = [], left: [Row] = [], waiting: Set<Int> = []
        for page in pages.sorted() {
            for row in rows(on: page, isNewest: page == newest) {
                // The pen always comes first.
                guard !Task.isCancelled, !tools.isWriting, let model else { return }
                guard row.open != nil || turnsNew, !model.preview.keepsInk(row.marks, on: page) else { continue }
                if isBlocked(row, on: page, in: model) {
                    waiting.insert(page)
                    deferredPages.insert(page)
                    continue
                }
                let (writing, item) = writing(of: row, in: model)
                guard var maker = await read(writing, marks: row.marks, on: page) else { return }
                maker.take(model.preview.fixes)
                if isBlocked(row, on: page, in: model) {
                    waiting.insert(page)
                    deferredPages.insert(page)
                    continue
                }
                let isAccepted = accepting == row.marks
                if row.isLooked, page == newest, !isAccepted {
                    await show(maker, row, item, on: page)
                    guard !Task.isCancelled else { return }
                }
                // More of it comes, or a sign is still to be chosen, so it
                // waits until then.
                if !isAccepted, row.isNewest,
                   (maker.lines.contains(where: \.isUnfinished) || model.preview.isAsking(about: row.marks)) {
                    waiting.insert(page)
                    continue
                }
                var row = row
                row.item = item
                if !isAccepted, row.isBehind, item != nil, !Self.isClear(maker) {
                    // Together they make no sense, but it can on its own.
                    row.item = nil
                    known[row.marks] = nil
                    guard let alone = await read(row.strokes, marks: row.marks, on: page) else { return }
                    maker = alone
                }
                guard (isAccepted ? !maker.isEmpty : Self.isClear(maker)) else {
                    left.append(row)
                    if row.item == nil { ask(about: maker, row, on: page, in: model) }
                    continue
                }
                do {
                    let text = try await maker.text(pictures: pictures, folder: model.folder)
                    if isBlocked(row, on: page, in: model) {
                        waiting.insert(page)
                        deferredPages.insert(page)
                        continue
                    }
                    ready.append(Ready(row: row, page: page, maker: maker, text: text, writing: row.item == nil ? row.strokes : writing))
                } catch {
                    if isBlocked(row, on: page, in: model) {
                        waiting.insert(page)
                        deferredPages.insert(page)
                        continue
                    }
                    model.saveError = error.localizedDescription
                    left.append(row)
                    if row.item == nil { ask(about: maker, row, on: page, in: model) }
                }
            }
        }
        if !ready.isEmpty { await model?.preview.isSeen() }
        // Everything changes in one moment, and "Undo" takes back all of it.
        guard await tools.rests(), !Task.isCancelled, let model else { return }
        if newest.map(waiting.contains) != true { model.preview.hide() }
        for row in left {
            if let place = open.firstIndex(where: { $0.item.id == row.open }) { open[place].tried = row.marks } else { seen.formUnion(row.strokes.map(Self.time)) }
        }
        for one in ready where !model.preview.keepsInk(one.row.marks, on: one.page) {
            if isBlocked(one.row, on: one.page, in: model) {
                waiting.insert(one.page)
                deferredPages.insert(one.page)
                continue
            }
            put(one, in: model)
        }
        for one in open where lastLine > one.since {
            let strokes = ink(of: one)
            if strokes.isEmpty {
                // All of it is rubbed out.
                open.removeAll { $0.item.id == one.item.id }
            } else if !one.tried.isEmpty, one.tried == Set(strokes.map(\.mark)), !isLast(strokes, on: one.key, in: model) {
                // Nobody can read it, and the pen is somewhere else by now.
                open.removeAll { $0.item.id == one.item.id }
                seen.formUnion(strokes.map(Self.time))
            } else if Self.shapes(of: strokes) == one.shapes {
                close(one)
            }
        }
        pages = waiting
        known = [:]
        model.questions.penRests()
        if !deferredPages.isEmpty, held.isEmpty, model.picked == nil {
            deferredPages = []
            scheduleRetry()
        } else if !deferredPages.isEmpty, held.isEmpty {
            needsResume = true
        }
    }

    /// `nil` when the pen came down again.
    private func read(_ writing: [PKStroke], marks: Set<PKStroke.Mark>, on page: Int) async -> TypeMakerModel? {
        if let maker = known[marks] { return maker }
        let maker = TypeMakerModel(strokes: writing, page: page, isDark: false)
        maker.size = size.map { maker.size(near: $0) } ?? maker.size
        await maker.read()
        guard !Task.isCancelled else { return nil }
        known[marks] = maker
        return maker
    }

    /// Every sign is sure, and none was missed.
    static func isClear(_ maker: TypeMakerModel) -> Bool {
        guard maker.error == nil, !maker.isEmpty, maker.unsureCount == 0, maker.lines.allSatisfy({
            !$0.isEmpty && !$0.missesInk && ($0.kind != .words || ($0.wordConfidence ?? 0) >= 0.8)
        }) else { return false }
        // One sign alone can be a tick, a dash or an arrow on a slide.
        return maker.lines.reduce(0) { $0 + ($1.kind == .words ? $1.words.count { !$0.isWhitespace } : $1.signs.count(where: \.isVisible)) } > 1
    }

    // MARK: Which rows

    /// What someone changes, and then the new rows in the order of the page.
    func rows(on page: Int, isNewest: Bool) -> [Row] {
        var rows: [Row] = [], taken: Set<PKStroke.Mark> = []
        for one in open where one.item.page == page {
            let strokes = ink(of: one)
            let row = Row(strokes: strokes, isNewest: isNewest && model.map { isLast(strokes, on: one.key, in: $0) } == true, open: one.item.id)
            taken.formUnion(row.marks)
            if !row.strokes.isEmpty, Self.shapes(of: row.strokes) != one.shapes, row.marks != one.tried { rows.append(row) }
        }
        return turnsNew ? rows + newRows(on: page, isNewest: isNewest, without: taken) : rows
    }

    /// The newest line of the page is one of these.
    private func isLast(_ strokes: [PKStroke], on key: InkKey, in model: DocumentModel) -> Bool {
        let last = model.drawing(for: key).strokes.max { $0.path.creationDate < $1.path.creationDate }
        return last.map { last in strokes.contains { $0.mark == last.mark } } == true
    }

    private func newRows(on page: Int, isNewest: Bool, without taken: Set<PKStroke.Mark>) -> [Row] {
        guard let model else { return [] }
        let all = model.drawing(for: model.key(of: page)).strokes.filter { $0.ink.inkType != .marker && !taken.contains($0.mark) }
        // "Undo" or "Back to My Writing" brought them back.
        let back = all.map(Self.time).filter { Self.has($0, in: turned) }
        seen.formUnion(back)
        let isNew = all.map { $0.path.creationDate >= start && !Self.has(Self.time(of: $0), in: seen) }
        guard let last = all.indices.filter({ isNew[$0] }).max(by: { all[$0].path.creationDate < all[$1].path.creationDate }) else { return [] }
        // Only what is near the new lines counts, a page can be full.
        let fresh = all.indices.filter { isNew[$0] }.map { all[$0].renderBounds }
        let near = fresh.reduce(fresh[0]) { $0.union($1) }.insetBy(dx: -400, dy: -160)
        let there = all.indices.filter { all[$0].renderBounds.intersects(near) }
        var ink: [InkStroke] = [], owner: [Int] = []
        for number in there {
            for one in InkStroke.strokes(of: all[number]) {
                ink.append(one)
                owner.append(number)
            }
        }
        let items = model.items(on: page).filter { $0.writing != nil && $0.text != nil && $0.text == made[$0.id] }
        return InkLines.numbers(ink, gap: InkLines.readingGap).compactMap { row in
            let numbers = Set(row.map { owner[$0] }).sorted(), lines = row.map { ink[$0] }
            // It belongs to older writing, which nobody asked to change.
            guard numbers.contains(where: { isNew[$0] }), numbers.allSatisfy({ all[$0].path.creationDate >= start && !Self.has(Self.time(of: all[$0]), in: turned) }),
                  !Self.isMark(lines) else { return nil }
            var found = Row(strokes: numbers.map { all[$0] }, isNewest: isNewest && numbers.contains(last))
            let area = lines.bounds
            found.item = items.first { LateInk.isLate(area, for: Self.shown($0), size: CGFloat($0.text?.size ?? 20)) }
            if found.item == nil {
                found.item = items.first { $0.text?.lines.count == 1 && LateInk.goesOn(area, behind: Self.words(of: $0), size: CGFloat($0.text?.size ?? 20)) }
                found.isBehind = found.item != nil
            }
            return found
        }
    }

    /// A line under something, or a loop around it, is no writing.
    private static func isMark(_ lines: [InkStroke]) -> Bool {
        if lines.count == 1, let rect = lines.first?.bounds { return rect.height < rect.width * 0.12 || max(rect.width, rect.height) < 8 }
        return lines.contains { loop in
            guard let first = loop.points.first, let last = loop.points.last else { return false }
            let rect = loop.bounds, inside = lines.count { $0 != loop && rect.contains($0.bounds) }
            return inside > 1 && hypot(first.x - last.x, first.y - last.y) < max(rect.width, rect.height) * 0.25 && rect.width * rect.height > 0
                && inside * 2 >= lines.count - 1
        }
    }

    // MARK: What was forgotten

    private static func shown(_ item: PageItem) -> CGRect { item.rect.insetBy(dx: PageItem.padding, dy: PageItem.padding) }

    /// Only as wide as the words in it.
    private static func words(of item: PageItem) -> CGRect {
        var rect = shown(item)
        if let text = item.text {
            let width = min(rect.width, text.width)
            rect = CGRect(x: rect.minX + (rect.width - width) * text.side.share, y: rect.minY, width: width, height: rect.height)
        }
        return rect
    }

    private func writing(of row: Row, in model: DocumentModel) -> (all: [PKStroke], item: PageItem?) {
        guard let item = row.item, let old = model.writing(of: item),
              let all = row.isBehind ? LateInk.joined(row.strokes, behind: old, shownIn: Self.words(of: item))
                  : LateInk.joined(row.strokes, to: old, shownIn: Self.shown(item)) else { return (row.strokes, nil) }
        return (all, item)
    }

    // MARK: Onto the page

    private func put(_ one: Ready, in model: DocumentModel) {
        guard (turnsNew || one.row.open != nil), Self.isThere(one.row.strokes, on: one.page, in: model) else { return }
        do {
            let id: UUID?
            if let open = open.first(where: { $0.item.id == one.row.open }) {
                self.open.removeAll { $0.item.id == open.item.id }
                id = try model.close(open.item, with: one.text.looking(like: open.item.text), writing: one.row.strokes, before: open.area)
            } else if let item = one.row.item {
                id = try model.addToType(item, one.text.looking(like: item.text), writing: one.writing, taking: one.row.strokes)
            } else {
                id = try model.turnIntoType(one.text, strokes: one.row.strokes, colour: one.maker.colour, on: one.page, keeps: false, isChosen: false)
            }
            if one.row.open == nil { size = one.maker.size }
            if let id { made[id] = model.item(id)?.text }
            turned.formUnion(one.row.strokes.map(Self.time))
            if one.row.item != nil { turned.formUnion(one.writing.map(Self.time)) }
        } catch {
            model.saveError = error.localizedDescription
            seen.formUnion(one.row.strokes.map(Self.time))
        }
    }

    /// Not sure, but it looks like a formula of the cards.
    private func ask(about maker: TypeMakerModel, _ row: Row, on page: Int, in model: DocumentModel) {
        // One answer must be enough for the whole line.
        guard let question = maker.question, maker.lines.indices.filter({ maker.lines[$0].isUnsure }) == [question.line] else { return }
        let marks = row.marks
        guard !asked.contains(marks) else { return }
        asked.insert(marks)
        model.questions.ask(FormulaQuestions.Question(strokes: maker.strokes, formulas: question.formulas) { [weak model] in
            model.map { $0.liveType?.turnsNew == true && Self.isThere(row.strokes, on: page, in: $0) } ?? false
        } onPick: { [weak self, weak model] tex in
            maker.pick(tex)
            maker.learn()
            guard let self, let model else { return }
            Task {
                guard let text = try? await maker.text(pictures: self.pictures, folder: model.folder) else { return }
                // The line under the pen would get lost.
                while model.tools.isWriting { try? await Task.sleep(for: .milliseconds(100)) }
                self.put(Ready(row: row, page: page, maker: maker, text: text, writing: row.strokes), in: model)
            }
        })
    }

    /// The questions that are open or were answered.
    private var asked: Set<Set<PKStroke.Mark>> = []

    private static func isThere(_ strokes: [PKStroke], on page: Int, in model: DocumentModel) -> Bool {
        let there = Set(model.drawing(for: model.key(of: page)).strokes.map(\.mark))
        return strokes.allSatisfy { there.contains($0.mark) }
    }

    // MARK: Which strokes

    /// Files keep the time a little less exactly.
    private nonisolated static func time(of stroke: PKStroke) -> Int { Int((stroke.path.creationDate.timeIntervalSinceReferenceDate * 50).rounded()) }

    private static func has(_ time: Int, in all: Set<Int>) -> Bool { all.contains(time) || all.contains(time - 1) || all.contains(time + 1) }
}
