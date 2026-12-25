//
//  LiveType.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import PencilKit

/// Turns writing into type while someone writes: a line changes once the next
/// one has begun. Lines that are not clear stay as they were written.
@MainActor
final class LiveType {
    static let key = ReaderSettings.Keys.whileWriting

    /// Draws the formulas. It has to be on screen for that.
    let pictures = FormulaPage()

    private weak var model: DocumentModel?
    /// Older writing is never touched.
    private let start = Date.now
    /// By the time they were written: lines that were looked at once.
    private var seen: Set<Int> = []
    private var pages: Set<Int> = []
    private var size: Double?
    private var work: Task<Void, Never>?

    init(model: DocumentModel) { self.model = model }

    /// After each line of the pen.
    func wrote(on page: Int) {
        pages.insert(page)
        model?.questions.penMoves()
        work?.cancel()
        work = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.turnFinishedLines(newest: page)
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.model?.questions.penRests() }
        }
    }

    private func turnFinishedLines(newest page: Int) async {
        for other in pages.sorted() {
            for line in finishedLines(on: other, isNewest: other == page) {
                guard !Task.isCancelled, let model else { return }
                await turn(line, on: other, in: model)
            }
        }
        pages = [page]
    }

    /// New lines in the order of the page, without the one that is being
    /// written now.
    func finishedLines(on page: Int, isNewest: Bool) -> [[PKStroke]] {
        guard let model else { return [] }
        let strokes = model.drawing(for: model.key(of: page)).strokes.filter { stroke in
            stroke.ink.inkType != .marker && stroke.path.creationDate >= start && !wasSeen(stroke)
        }
        guard let last = strokes.indices.max(by: { strokes[$0].path.creationDate < strokes[$1].path.creationDate }) else { return [] }
        return InkLines.split(strokes.map(\.renderBounds)).filter { !isNewest || !$0.contains(last) }.map { $0.map { strokes[$0] } }
    }

    private func turn(_ strokes: [PKStroke], on page: Int, in model: DocumentModel) async {
        let maker = TypeMakerModel(strokes: strokes, page: page, isDark: false)
        maker.size = size.map { maker.size(near: $0) } ?? maker.size
        await maker.read()
        // Not marked as seen: after the next line of the pen it is read again.
        guard !Task.isCancelled else { return }
        strokes.forEach { seen.insert(Self.time(of: $0)) }
        guard maker.error == nil, !maker.isEmpty else { return }
        if maker.unsureCount == 0 { await put(maker, on: page, in: model) } else { ask(about: maker, on: page, in: model) }
    }

    private func put(_ maker: TypeMakerModel, on page: Int, in model: DocumentModel) async {
        guard let text = try? await maker.text(pictures: pictures, folder: model.folder) else { return }
        // Paper that changes would drop the line under the pen.
        while model.tools.isWriting { try? await Task.sleep(for: .milliseconds(300)) }
        guard Self.isThere(maker.strokes, on: page, in: model) else { return }
        size = maker.size
        try? model.turnIntoType(text, strokes: maker.strokes, colour: maker.colour, on: page, keeps: false, isChosen: false)
    }

    /// Not sure, but it looks like a formula of the cards.
    private func ask(about maker: TypeMakerModel, on page: Int, in model: DocumentModel) {
        // One answer must be enough for the whole line.
        guard let question = maker.question, maker.lines.indices.filter({ maker.lines[$0].isUnsure }) == [question.line] else { return }
        model.questions.ask(FormulaQuestions.Question(strokes: maker.strokes, formulas: question.formulas) { [weak model] in
            model.map { Self.isThere(maker.strokes, on: page, in: $0) } ?? false
        } onPick: { [weak self, weak model] tex in
            maker.pick(tex)
            maker.learn()
            guard let self, let model else { return }
            Task { await self.put(maker, on: page, in: model) }
        })
    }

    private static func isThere(_ strokes: [PKStroke], on page: Int, in model: DocumentModel) -> Bool {
        let there = Set(model.drawing(for: model.key(of: page)).strokes.map(\.mark))
        return strokes.allSatisfy { there.contains($0.mark) }
    }

    // MARK: Which ones

    /// Files keep the time a little less exactly.
    private static func time(of stroke: PKStroke) -> Int { Int((stroke.path.creationDate.timeIntervalSinceReferenceDate * 50).rounded()) }

    private func wasSeen(_ stroke: PKStroke) -> Bool {
        let time = Self.time(of: stroke)
        return seen.contains(time) || seen.contains(time - 1) || seen.contains(time + 1)
    }
}
