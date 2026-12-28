//
//  PenText.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import Observation
import PencilKit
import Theme
import UIKit

/// Something that is written with the pen and becomes type by itself, such as
/// the answer of a new card.
@Observable @MainActor
final class PenText {
    /// How rows of writing become lines of type.
    enum Style: Hashable, Sendable {
        case asWritten
        /// Every row is a point, or a step.
        case points, steps
    }

    nonisolated static let key = "pen.turnsIntoType"

    private(set) var ink: PKDrawing
    /// What was read in it last. It stays while more is written, so nothing
    /// jumps under the pen.
    var maker: TypeMakerModel? { isEmpty ? nil : next.flatMap { $0.lines.isEmpty && $0.error == nil ? nil : $0 } ?? last }
    private var last: TypeMakerModel?
    /// The one for all of the ink. `nil` while the pen is moving.
    private var next: TypeMakerModel?
    /// The readers are looking at it now.
    private(set) var isBusy = false
    /// Someone can want the card in their own writing.
    private(set) var isTyped: Bool

    @ObservationIgnored private let wasEmpty: Bool
    /// The pens that write it. They know when someone has stopped.
    @ObservationIgnored weak var tools: WritingTools?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var reader: Task<Void, Never>?
    /// Is read, and shown when the pen has rested.
    @ObservationIgnored private var making: TypeMakerModel?
    @ObservationIgnored private let defaults: UserDefaults

    @ObservationIgnored private let known: [ReadLine]

    /// - Parameters:
    ///   - ink: what is there already, such as a long derivation. It stays as
    ///     it is until someone wants it as type.
    ///   - reading: what was read in it before.
    init(ink: PKDrawing = PKDrawing(), reading: SavedReading? = nil, defaults: UserDefaults = .standard) {
        self.ink = ink
        self.defaults = defaults
        wasEmpty = ink.strokes.isEmpty
        known = reading?.lines(in: InkStroke.strokes(of: ink.strokes)) ?? []
        isTyped = wasEmpty ? defaults.object(forKey: Self.key) as? Bool ?? true : reading?.isShown == true
        if !wasEmpty { read(isWritten: true) }
    }

    /// For the next time.
    var reading: SavedReading { SavedReading(lines: maker?.finished ?? known, isShown: isTyped) }

    func setTyped(_ isOn: Bool) {
        isTyped = isOn
        if wasEmpty { defaults.set(isOn, forKey: Self.key) }
        if isOn, next == nil { read(isWritten: true) }
    }

    var isEmpty: Bool { ink.strokes.isEmpty }
    /// Signs that the readers are not sure about.
    var unsureCount: Int { next?.unsureCount ?? 0 }
    /// More was written, or the readers are not done with it.
    var isReading: Bool { isTyped && !isEmpty && (next.map { $0.isReading || $0.reading == nil && $0.error == nil } ?? true) }

    func changed(_ new: PKDrawing) {
        ink = new
        last = maker ?? last
        next = nil
        read(isWritten: false)
    }

    /// Every new line starts it again. The readers of this iPad begin after a
    /// part of the wait, but nothing is shown before the pen has rested for all
    /// of it: half a formula would be read as another one.
    /// - Parameter isWritten: nobody writes on, so there is nothing to wait for.
    private func read(isWritten: Bool) {
        work?.cancel()
        reader?.cancel()
        (reader, making, isBusy) = (nil, nil, false)
        guard isTyped, !ink.strokes.isEmpty else { return }
        work = Task { [weak self] in
            if !isWritten { await self?.rests(share: ReaderSettings.early) }
            // Someone is changing a sign of the lines before.
            while !Task.isCancelled, self?.last?.touched != nil { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            self?.start()
            if !isWritten { await self?.rests(share: 1) }
            guard !Task.isCancelled else { return }
            self?.show()
        }
    }

    private func rests(share: Double) async {
        if let tools { await tools.rests(share: share) } else { try? await Task.sleep(for: .seconds(ReaderSettings.wait(defaults) * share)) }
    }

    private func start() {
        guard reader == nil else { return }
        let new = TypeMakerModel(strokes: ink.strokes, page: 0, isDark: false, known: last?.finished ?? known)
        (making, isBusy) = (new, true)
        reader = Task { [weak self] in
            await new.read()
            if self?.making === new { self?.isBusy = false }
        }
    }

    /// Also when a better answer is still on its way.
    private func show() { next = making }

    /// Someone is done and does not wait for the pen to rest.
    func finish() async {
        guard isTyped, !isEmpty else { return }
        last?.touched = nil
        if next == nil {
            work?.cancel()
            start()
            show()
        }
        await reader?.value
        next?.learn()
    }

    // MARK: Result

    /// `nil` when it stays as it was written.
    var lines: [WrittenLine]? {
        guard isTyped, let next, !next.isReading, !next.isEmpty else { return nil }
        return WrittenText.lines(of: next.lines.filter { !$0.isEmpty }, isWord: KnownWords.check())
    }

    /// For the side of a card, with its formulas as LaTeX.
    func words(_ style: Style = .asWritten) -> String? {
        lines.map { lines in
            TypedText(lines: lines.map { line in
                let parts = line.pieces.map { piece -> TypedText.Stretch in
                    switch piece {
                    case .words(let words): .init(text: words)
                    case .formula(let tex): .init(TypedText.Formula(tex: tex, file: "", size: .zero, depth: 0))
                    }
                }
                return TypedText.Line(style: line.style(style), parts: Array(parts.map { [$0] }.joined(separator: [.init(text: " ")])))
            }).forCard
        }
    }

    /// The writing itself. Also beside the type, when that has signs nobody is
    /// sure about.
    var picture: UIImage? { !isEmpty && (lines == nil || unsureCount > 0) ? ink.pictureOnPaper() : nil }

    /// The same for a box of a map, with a picture of every formula.
    func parts(_ style: Style, pictures: FormulaPage, folder: WritingFolder) async throws -> [MapPart] {
        guard !isEmpty else { return [] }
        let written = try MapPart(ink, in: folder)
        guard let lines, unsureCount == 0, case .writing(let file) = written.content else { return [written] }
        var text = TypedText()
        for line in lines {
            guard var new = try? await TypedText.Line(line, pictures: pictures, folder: folder) else { return [written] }
            new.style = line.style(style)
            text.lines.append(new)
        }
        return [MapPart(.words(text), written: file)]
    }
}

extension WrittenLine {
    func style(_ wanted: PenText.Style) -> TypedText.LineStyle {
        switch wanted {
        case .points: .bullet
        case .steps: .number
        case .asWritten: start == .bullet ? .bullet : start == .number ? .number : .text
        }
    }
}
