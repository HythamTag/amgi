//
//  TypeMakerModel.swift
//  SubjectsFeature
//

import AppCore
import Foundation
import Handwriting
import Observation
import OSLog
import PencilKit
import Theme
import UIKit

/// Handwriting on its way to typed words and formulas.
@Observable @MainActor
final class TypeMakerModel: Identifiable {
    let strokes: [PKStroke]
    let page: Int
    let colour: WordTint
    /// Of the letters, one of `TypedText.sizes`.
    @ObservationIgnored var size: Double
    var letters = Letters.usual
    private(set) var lines: [ReadLine] = []
    private(set) var reading: Reading?
    private(set) var isReading = false
    private(set) var isMaking = false
    /// The sign or line that is being changed.
    var touched: TouchedSign?
    var error: String?
    /// How often someone changed something.
    private(set) var changes = 0

    /// Formulas of the cards that one of the lines could be.
    struct Question: Equatable {
        var line: Int
        var formulas: [String]
    }

    private(set) var question: Question?
    /// Lines that are none of them.
    @ObservationIgnored private var answered: Set<Int> = []

    /// Lines that someone changed. A later answer leaves them alone.
    @ObservationIgnored private var own: Set<Int> = [] {
        didSet {
            changes += 1
            ask()
        }
    }
    @ObservationIgnored private let ink: [InkStroke]
    @ObservationIgnored private let known: [ReadLine]
    @ObservationIgnored private let isDark: Bool
    @ObservationIgnored private let reader: WritingReader
    @ObservationIgnored private let learned: LearnedStore
    /// The read in progress, owned by the model so a sheet that is rebuilt
    /// does not cancel it halfway and leave the side empty.
    @ObservationIgnored private var readingTask: Task<Void, Never>?
    @ObservationIgnored private var readingToken: UUID?

    /// - Parameter known: lines of the same writing that are finished.
    init(
        strokes: [PKStroke], page: Int, isDark: Bool, known: [ReadLine] = [], reader: WritingReader = WritingReader(), learned: LearnedStore = .shared
    ) {
        self.strokes = strokes
        self.known = known
        self.page = page
        self.reader = reader
        self.learned = learned
        self.isDark = isDark
        ink = InkStroke.strokes(of: strokes)
        size = Self.size(for: ink)
        colour = Self.colour(of: strokes)
    }

    /// The writing as it is on the page.
    @ObservationIgnored private(set) lazy var picture: UIImage? = {
        let drawing = PKDrawing(strokes: strokes), rect = drawing.bounds.insetBy(dx: -10, dy: -10)
        return rect.isEmpty || rect.isInfinite ? nil : drawing.picture(of: rect, scale: 2, isDark: isDark)
    }()

    var isEmpty: Bool { lines.allSatisfy(\.isEmpty) }
    var canReadAsFormula: Bool { !ink.isEmpty && isEmpty && !isReading }
    var hasUnreadLines: Bool { lines.contains(where: \.isEmpty) }
    var canReplaceWriting: Bool { !isReading && !isEmpty && !hasUnreadLines }
    var unsureCount: Int { lines.filter { $0.kind == .formula }.reduce(0) { $0 + $1.signs.count(where: \.isUnsure) } }

    // MARK: Reading

    /// Starts reading in a task owned by this model so a sheet rebuild does not
    /// cancel an in-flight read and leave the typed side empty.
    func startReading(trace: Bool = false, asFormula: Bool = false) {
        guard (!isReading && readingTask == nil) || asFormula, reading == nil || (asFormula && isEmpty) else { return }
        guard !ink.isEmpty else {
            error = L("There is no writing to read here. A highlighter writes no words.")
            return
        }
        let previous = readingTask
        previous?.cancel()
        if asFormula { resetForFormula() }
        isReading = true
        let token = UUID()
        readingToken = token
        readingTask = Task { @MainActor [weak self] in
            await previous?.value
            guard !Task.isCancelled, let self, self.readingToken == token else { return }
            defer {
                if self.readingToken == token {
                    self.isReading = false
                    self.readingTask = nil
                    self.readingToken = nil
                }
            }
            await self.performRead(trace: trace, asFormula: asFormula)
        }
    }

    /// The sheet went away, so nobody waits for this reading any more.
    func cancelReading() {
        readingTask?.cancel()
        readingTask = nil
        readingToken = nil
        isReading = false
    }

    func read(trace: Bool = false, asFormula: Bool = false) async {
        guard !isReading, reading == nil || (asFormula && isEmpty) else { return }
        if asFormula { resetForFormula() }
        guard !ink.isEmpty else {
            error = L("There is no writing to read here. A highlighter writes no words.")
            return
        }
        isReading = true
        defer { isReading = false }
        await performRead(trace: trace, asFormula: asFormula)
    }

    private func resetForFormula() {
        touched = nil
        error = nil
        question = nil
        reading = nil
        lines = []
        own = []
        answered = []
    }

    private func performRead(trace: Bool, asFormula: Bool) async {
        if trace {
            Log.reader.notice("Turn Into Type started: \(self.strokes.count, privacy: .public) selected strokes, \(self.ink.count, privacy: .public) readable strokes, \(self.reader.settings.place.rawValue, privacy: .public) routing, \(self.reader.settings.model.rawValue, privacy: .public) formula model")
        }
        do {
            try await reader.read(ink, known: known, asFormula: asFormula) { [weak self] result in
                if trace {
                    let unread = result.lines.count(where: \.isEmpty)
                    let formulas = result.lines.count { $0.kind == .formula }
                    Log.reader.notice("Turn Into Type reading: \(result.lines.count, privacy: .public) lines, \(formulas, privacy: .public) formulas, \(unread, privacy: .public) empty, waiting: \(result.isWaiting, privacy: .public), reader error: \(result.problem != nil, privacy: .public)")
                }
                await self?.take(result)
            }
        } catch is CancellationError {
            if trace { Log.reader.notice("Turn Into Type reading cancelled") }
        } catch {
            if trace {
                let fault = error as NSError
                Log.reader.error("Turn Into Type recognition failed: \(fault.domain, privacy: .public) \(fault.code, privacy: .public)")
            }
            if reading?.problem == nil { self.error = error.localizedDescription }
        }
    }

    private func take(_ new: Reading) {
        reading = new
        defer { ask() }
        guard lines.count == new.lines.count else {
            lines = new.lines
            return
        }
        for number in lines.indices where !own.contains(number) { lines[number] = new.lines[number] }
        // Another answer can have other signs at that place.
        if let line = touched?.line, !own.contains(line) { touched = nil }
    }

    /// What needs no other look: everything once the readers are done, until
    /// then what someone changed and what was finished before.
    var finished: [ReadLine] {
        if let reading, !reading.isWaiting, !isReading { return lines }
        return own.sorted().map { lines[$0] } + known
    }

    // MARK: From the cards

    private func ask() {
        guard ReaderSettings.suggestsCardFormulas else {
            question = nil
            return
        }
        question = lines.indices.lazy.filter { !self.own.contains($0) && !self.answered.contains($0) }.compactMap { number in
            let formulas = self.lines[number].guesses(among: self.reader.formulas)
            return formulas.isEmpty ? nil : Question(line: number, formulas: formulas)
        }.first
    }

    func pick(_ tex: String) {
        if let question { setTeX(tex, line: question.line) }
    }

    func pickNone() {
        guard let question else { return }
        answered.insert(question.line)
        ask()
    }

    // MARK: Changes

    var touchedSign: ReadSign? {
        guard let touched, let sign = touched.sign, lines.indices.contains(touched.line), lines[touched.line].signs.indices.contains(sign) else { return nil }
        return lines[touched.line].signs[sign]
    }

    func choose(_ text: String) {
        guard let touched, let sign = touched.sign, let old = touchedSign else { return }
        own.insert(touched.line)
        lines[touched.line].signs[sign] = ReadSign(text, sureness: 1, others: ([old.text] + old.choices).filter { $0 != text })
        self.touched = nil
    }

    /// What someone chose in the small preview on the page.
    func take(_ fixes: SignFixes) {
        guard let read = reading?.lines, read.count == lines.count else { return }
        for (number, line) in fixes.applied(to: read).enumerated() where line.signs != read[number].signs && line.signs != lines[number].signs {
            lines[number].signs = line.signs
            own.insert(number)
        }
    }

    func setWords(_ words: String) {
        guard let line = touched?.line, lines.indices.contains(line) else { return }
        own.insert(line)
        lines[line].words = words
        touched = nil
    }

    func setTeX(_ tex: String, line: Int) {
        guard lines.indices.contains(line) else { return }
        own.insert(line)
        lines[line] = lines[line].corrected(tex)
        touched = nil
    }

    /// My own writing of one line.
    func ink(line: Int) -> PKDrawing? {
        lines.indices.contains(line) ? PKDrawing(strokes: PKDrawing(strokes: strokes).strokes(in: lines[line].rect.insetBy(dx: -4, dy: -4))) : nil
    }

    /// It was a formula after all, or it was words.
    func read(line: Int, as kind: LineKind) async {
        guard !isReading, lines.indices.contains(line) else { return }
        touched = nil
        isReading = true
        defer { isReading = false }
        do {
            let new = try await reader.read(lines[line], as: kind)
            own.insert(line)
            lines[line] = new
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The one sign was written again. What the reader sees now comes first.
    func readAgain(_ strokes: [PKStroke]) async {
        guard touchedSign != nil else { return }
        do {
            let line = try await reader.read(ReadLine(strokes: InkStroke.strokes(of: strokes)), as: .formula)
            guard let found = line.signs.first(where: \.isVisible) else { return }
            choose(found.text)
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Result

    /// Typed words with formulas between them, as large as the writing.
    func text(pictures: FormulaPage, folder: WritingFolder) async throws -> TypedText {
        isMaking = true
        defer { isMaking = false }
        var text = TypedText(font: letters, size: size), last: CGRect?
        let read = lines.filter { !$0.isEmpty }
        for line in WrittenText.lines(of: read, isWord: KnownWords.check()) {
            let rect = line.lines.flatMap { read[$0].strokes }.bounds
            // Space that someone left between two lines stays there.
            if let last, rect.minY - last.maxY > CGFloat(size) * 1.6 { text.lines.append(TypedText.Line()) }
            last = rect
            text.lines.append(try await TypedText.Line(line, pictures: pictures, folder: folder))
        }
        return text
    }

    /// `formula` writes what stands for a formula.
    func plain(_ formula: (String) -> String) -> String {
        lines.filter { !$0.isEmpty }.map { $0.kind == .words ? $0.words : formula($0.signs.tex) }.joined(separator: "\n")
    }

    /// Someone took it over, so now it is right.
    func learn() {
        guard ReaderSettings.learns else { return }
        for line in lines { try? learned.learn(from: line) }
    }

    /// The size of the line before, when this one is about as large.
    func size(near last: Double) -> Double {
        guard let old = TypedText.sizes.firstIndex(of: last), let new = TypedText.sizes.firstIndex(of: size) else { return size }
        return abs(old - new) <= 1 ? last : size
    }

    static func size(for ink: [InkStroke]) -> Double {
        guard !ink.isEmpty else { return 20 }
        let wanted = Double(InkLines.letterHeight(of: ink.map(\.bounds))) * 1.3
        return TypedText.sizes.min { abs($0 - wanted) < abs($1 - wanted) } ?? 20
    }

    /// Of most of the ink.
    static func colour(of strokes: [PKStroke]) -> WordTint {
        var length: [WordTint: Int] = [:]
        for stroke in strokes where stroke.ink.inkType != .marker { length[WordTint(near: stroke.ink.color), default: 0] += max(stroke.path.count, 1) }
        return length.max { $0.value < $1.value }?.key ?? .black
    }
}

enum TypeMakerError: LocalizedError {
    case formula(String), selectionChanged

    var errorDescription: String? {
        switch self {
        case .formula(let tex): L("This formula can't be drawn yet: \(tex). Tap it and choose Formula Keys to change it.")
        case .selectionChanged: L("The selection changed before the typed result could be placed. Select the writing again.")
        }
    }
}

extension WordTint {
    /// The nearest one of the four.
    init(near colour: UIColor) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        unsafe colour.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let most = max(red, green, blue), least = min(red, green, blue)
        guard most - least > 0.2 else {
            self = .black
            return
        }
        self = most == blue ? .blue : most == green ? .green : .red
    }
}

extension PKDrawing {
    /// The lines of the pen that lie inside, at least for the most part.
    func strokes(in rect: CGRect) -> [PKStroke] {
        strokes.filter { stroke in
            let area = stroke.renderBounds, inside = area.intersection(rect)
            guard !inside.isNull else { return false }
            return inside.width * inside.height >= area.width * area.height * 0.6
        }
    }
}

extension TypedText.Line {
    /// With a picture of every formula in it.
    @MainActor
    init(_ line: WrittenLine, pictures: FormulaPage, folder: WritingFolder) async throws {
        self.init(style: line.start == .bullet ? .bullet : line.start == .number ? .number : .text)
        for piece in line.pieces {
            // Between a word and a formula there is always a space.
            if !parts.isEmpty { parts.append(.init(text: " ")) }
            switch piece {
            case .words(let words): parts.append(.init(text: words))
            case .formula(let tex): parts.append(.init(try await TypedText.Formula(tex, pictures: pictures, folder: folder)))
            }
        }
        join()
    }
}

extension TypedText.Formula {
    @MainActor
    init(_ tex: String, pictures: FormulaPage, folder: WritingFolder) async throws {
        guard let picture = await pictures.picture(of: tex) else { throw TypeMakerError.formula(tex) }
        self.init(tex: tex, file: try folder.addItemFile(picture.data, kind: "formula", type: "pdf"), size: picture.size, depth: picture.depth)
    }
}
