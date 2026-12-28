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

        var marks: Set<PKStroke.Mark> { Set(strokes.map(\.mark)) }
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
    /// Older writing is never touched.
    private let start = Date.now
    /// By the time they were written: rows that were looked at once.
    private var seen: Set<Int> = []
    /// Those that are type now. When they are back, someone wants them so.
    private var turned: Set<Int> = []
    private var pages: Set<Int> = []
    private var size: Double?
    private var work: Task<Void, Never>?
    /// What was read before the pen came down again. Rows that did not change
    /// are not read twice.
    private var known: [Set<PKStroke.Mark>: TypeMakerModel] = [:]
    /// The words as they came onto the page. Someone can change them, and then
    /// they are not read again.
    private var made: [UUID: TypedText] = [:]

    init(model: DocumentModel) { self.model = model }

    /// After each line of the pen.
    func wrote(on page: Int) {
        pages.insert(page)
        model?.questions.penMoves()
        work?.cancel()
        work = Task { [weak self] in await self?.turn(newest: page) }
    }

    private func turn(newest: Int) async {
        guard let tools = model?.tools, await tools.rests(share: ReaderSettings.early) else { return }
        var ready: [Ready] = [], left: [Row] = [], waiting: Set<Int> = []
        for page in pages.sorted() {
            for row in rows(on: page, isNewest: page == newest) {
                // The pen always comes first.
                guard !Task.isCancelled, !tools.isWriting, let model else { return }
                let (writing, item) = writing(of: row, in: model)
                guard let maker = await read(writing, marks: row.marks, on: page) else { return }
                // More of it comes, so it waits until then.
                if row.isNewest, maker.lines.contains(where: \.isUnfinished) {
                    waiting.insert(page)
                    continue
                }
                var row = row
                row.item = item
                guard Self.isClear(maker), let text = try? await maker.text(pictures: pictures, folder: model.folder) else {
                    left.append(row)
                    if row.item == nil { ask(about: maker, row, on: page, in: model) }
                    continue
                }
                ready.append(Ready(row: row, page: page, maker: maker, text: text, writing: writing))
            }
        }
        // Everything changes in one moment, and "Undo" takes back all of it.
        guard await tools.rests(), !Task.isCancelled, let model else { return }
        for row in left { seen.formUnion(row.strokes.map(Self.time)) }
        for one in ready { put(one, in: model) }
        pages = waiting
        known = [:]
        model.questions.penRests()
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
        guard maker.error == nil, !maker.isEmpty, maker.unsureCount == 0, maker.lines.allSatisfy({ !$0.isEmpty && !$0.missesInk }) else { return false }
        // One sign alone can be a tick, a dash or an arrow on a slide.
        return maker.lines.reduce(0) { $0 + ($1.kind == .words ? $1.words.count { !$0.isWhitespace } : $1.signs.count(where: \.isVisible)) } > 1
    }

    // MARK: Which rows

    /// New rows in the order of the page.
    func rows(on page: Int, isNewest: Bool) -> [Row] {
        guard let model else { return [] }
        let all = model.drawing(for: model.key(of: page)).strokes.filter { $0.ink.inkType != .marker }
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
        return InkLines.numbers(ink, gap: Self.gap).compactMap { row in
            let numbers = Set(row.map { owner[$0] }).sorted(), lines = row.map { ink[$0] }
            // It belongs to older writing, which nobody asked to change.
            guard numbers.contains(where: { isNew[$0] }), numbers.allSatisfy({ all[$0].path.creationDate >= start && !Self.has(Self.time(of: all[$0]), in: turned) }),
                  !Self.isMark(lines) else { return nil }
            var found = Row(strokes: numbers.map { all[$0] }, isNewest: isNewest && numbers.contains(last))
            found.item = items.first { LateInk.isLate(lines.bounds, for: Self.shown($0), size: CGFloat($0.text?.size ?? 20)) }
            return found
        }
    }

    /// Between two columns there is more room than this many letters.
    private static let gap: CGFloat = 4.5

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

    private func writing(of row: Row, in model: DocumentModel) -> (all: [PKStroke], item: PageItem?) {
        guard let item = row.item, let old = model.writing(of: item), let all = LateInk.joined(row.strokes, to: old, shownIn: Self.shown(item)) else {
            return (row.strokes, nil)
        }
        return (all, item)
    }

    // MARK: Onto the page

    private func put(_ one: Ready, in model: DocumentModel) {
        guard Self.isThere(one.row.strokes, on: one.page, in: model) else { return }
        do {
            let id: UUID?
            if let item = one.row.item {
                id = try model.addToType(item, one.text, writing: one.writing, taking: one.row.strokes)
            } else {
                id = try model.turnIntoType(one.text, strokes: one.row.strokes, colour: one.maker.colour, on: one.page, keeps: false, isChosen: false)
            }
            size = one.maker.size
            if let id { made[id] = model.item(id)?.text }
            turned.formUnion(one.row.strokes.map(Self.time))
            if one.row.item != nil { turned.formUnion(one.writing.map(Self.time)) }
        } catch {
            // The disk is full, for example. The writing stays then.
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
            model.map { Self.isThere(row.strokes, on: page, in: $0) } ?? false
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
    private static func time(of stroke: PKStroke) -> Int { Int((stroke.path.creationDate.timeIntervalSinceReferenceDate * 50).rounded()) }

    private static func has(_ time: Int, in all: Set<Int>) -> Bool { all.contains(time) || all.contains(time - 1) || all.contains(time + 1) }
}
