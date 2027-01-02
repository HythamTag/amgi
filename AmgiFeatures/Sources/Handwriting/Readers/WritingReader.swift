//
//  WritingReader.swift
//  Handwriting
//

package import CoreGraphics
package import Foundation
import Theme
import UIKit

/// Turns writing into lines of words and formulas with the readers that
/// someone chose.
package struct WritingReader: Sendable {
    package var settings: ReaderSettings
    package var learned: LearnedSigns
    /// What is written is often one of these.
    package var formulas: KnownFormulas
    /// Words of the cards that no dictionary has.
    package var names: [String]
    /// How somebody on the network is asked.
    var ask: @Sendable (ReaderSettings.Place, [[InkStroke]]) async throws -> [String] = Self.ask
    /// How this iPad is asked. Kept injectable so routing and fallback can be tested.
    var readLocally: @Sendable (FormulaModel, [InkStroke], LearnedSigns) async throws -> [ReadSign] = Self.readLocally
    var isSetUp: @Sendable (ReaderSettings.Place) -> Bool = { $0.isSetUp }

    package init(
        settings: ReaderSettings = .current, learned: LearnedSigns = LearnedStore.shared.signs,
        formulas: KnownFormulas = KnownFormulaStore.shared.formulas, names: [String] = KnownFormulaStore.shared.names
    ) {
        self.settings = settings
        self.learned = learned
        self.formulas = formulas
        self.names = names
    }

    /// First what this device reads, a moment later the better answer of
    /// somebody on the network.
    /// - Parameter known: lines that are finished. With the same ink they are
    ///   not read again, and keep what someone changed.
    package func read(
        _ strokes: [InkStroke], known: [ReadLine] = [], asFormula: Bool = false,
        onChange: (Reading) async -> Void
    ) async throws {
        let lines = if asFormula, !strokes.isEmpty {
            [ReadLine(strokes: strokes, kind: .formula)]
        } else {
            try await words(in: strokes).map { $0.known(from: known) }
        }
        try await readFormulas(in: lines, onChange: onChange)
    }

    /// The best that all readers find. A formula that nobody could read is
    /// empty.
    /// - Parameter known: with the same ink these are not read again.
    package func read(_ strokes: [InkStroke], known: [ReadLine] = []) async -> [ReadLine] {
        guard let found = try? await words(in: strokes) else { return [] }
        var lines = found.map { $0.known(from: known) }
        try? await readFormulas(in: lines) { lines = $0.lines }
        return lines
    }

    /// The rows with their words. The formulas between them are empty.
    private func words(in strokes: [InkStroke]) async throws -> [ReadLine] {
        var lines: [ReadLine] = []
        for strokes in InkLines.split(strokes, gap: InkLines.readingGap) {
            try Task.checkCancellation()
            let words: WordReader.Found
            do {
                words = try await WordReader.read(strokes, languages: settings.languages.codes, names: names)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                words = WordReader.Found()
            }
            let parts = await RowPart.split(words, strokes: strokes, languages: settings.languages.codes)
            try Task.checkCancellation()
            for (number, part) in parts.enumerated() {
                let own = part.strokes.map { strokes[$0] }
                var line = ReadLine(strokes: own, kind: part.kind, isBeside: number > 0)
                if part.kind == .words {
                    line.words = part.words
                    line.wordConfidence = words.sureness
                    if let better = await StrokeWords.read(own, languages: settings.languages.codes) {
                        line.words = OwnWords.agreed(better, seen: part.words, names: names)
                        let seen = part.words.lowercased().filter { $0.isLetter || $0.isNumber }
                        let read = line.words.lowercased().filter { $0.isLetter || $0.isNumber }
                        if seen != read { line.wordConfidence = 0 }
                    }
                    try Task.checkCancellation()
                }
                lines.append(line)
            }
        }
        return lines
    }

    /// Lines that someone calls a formula or words after all.
    package func read(_ line: ReadLine, as kind: LineKind) async throws -> ReadLine {
        var new = line
        new.kind = kind
        switch kind {
        case .words where new.words.isEmpty:
            let codes = settings.languages.codes
            if let words = await StrokeWords.read(line.strokes, languages: codes) {
                new.words = words
            } else {
                new.words = try await WordReader.read(line.strokes, languages: codes, names: names).text
            }
        case .formula where new.signs.isEmpty:
            try await readFormulas(in: [new]) { reading in new = reading.lines[0] }
        default: break
        }
        return new
    }

    func readFormulas(in lines: [ReadLine], onChange: (Reading) async -> Void) async throws {
        let formulas = lines.indices.filter { lines[$0].kind == .formula && lines[$0].signs.isEmpty }
        guard !formulas.isEmpty else { return await onChange(Reading(lines: lines, source: .words)) }
        var reading = Reading(lines: lines, source: .onDevice(settings.model))
        var localError: (any Error)?
        for place in formulas {
            try Task.checkCancellation()
            do {
                let signs = learned.applied(to: try await readLocally(settings.model, lines[place].strokes, learned))
                reading.lines[place].signs = self.formulas.fitted(signs)
                reading.lines[place].read = signs
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                localError = localError ?? error
            }
        }
        let helpers = settings.place.helpers(beside: settings.model, isSetUp: isSetUp)
        var remaining = formulas.filter { settings.checking == .always || Self.needsExtraRead(reading.lines[$0]) }
        guard !remaining.isEmpty else { return await onChange(reading) }
        guard !helpers.isEmpty else {
            let missing: ReadingError? = switch settings.place {
            case .automatic, .device: nil
            case .online: .noToken
            case .computer, .gemini: .notConnected
            }
            let failure = localError.map { error -> any Error in
                if let missing { return missing }
                return error
            }
            reading.problem = failure?.localizedDescription ?? missing?.localizedDescription
            await onChange(reading)
            if let failure, reading.lines.allSatisfy(\.isEmpty) { throw failure }
            return
        }
        reading.isWaiting = true
        var asked = false
        var problem: (any Error)?
        for helper in helpers where !remaining.isEmpty {
            let requested = remaining
            reading.checking = helper
            await onChange(reading)
            do {
                let found = try await ask(helper, requested.map { lines[$0].strokes })
                guard found.count == requested.count else { throw ReadingError.badAnswer }
                asked = true
                for (place, tex) in zip(requested, found) where !tex.isEmpty {
                    let signs = checked(TeXSigns.split(tex), against: reading.lines[place].read)
                    guard !signs.isEmpty, !Self.isWorse(signs, than: reading.lines[place]) else { continue }
                    reading.lines[place].signs = self.formulas.fitted(signs)
                    reading.lines[place].read = signs
                    remaining.removeAll { $0 == place }
                    reading.source = .online(helper)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                problem = problem ?? error
            }
        }
        reading.isWaiting = false
        reading.checking = nil
        var failure: (any Error)?
        if !remaining.isEmpty {
            failure = problem ?? localError
            if let failure {
                reading.problem = reading.lines.allSatisfy(\.isEmpty) ? failure.localizedDescription : Self.reason(failure)
            } else if asked {
                reading.problem = L("The extra readers found no usable formula. The on-device reading is still shown.")
            }
        }
        await onChange(reading)
        if let failure, reading.lines.allSatisfy(\.isEmpty) { throw failure }
    }

    /// An uncertain local result is the only one sent in the default mode.
    package static func needsExtraRead(_ line: ReadLine) -> Bool {
        line.isEmpty || line.isUnsure || line.missesInk || line.isUnfinished
    }

    /// This device has a sign for all of the ink, and the answer has not. Such
    /// an answer is about something else, or it is only half of it.
    static func isWorse(_ answer: [ReadSign], than own: ReadLine) -> Bool {
        !own.signs.isEmpty && !own.missesInk && InkCheck.misses(answer, in: own.strokes)
    }

    /// The LaTeX of each line, empty where nothing was found.
    @Sendable
    private static func ask(_ place: ReaderSettings.Place, _ lines: [[InkStroke]]) async throws -> [String] {
        let kind: AssistantKind
        switch place {
        case .computer: kind = .computer
        case .gemini: kind = .gemini
        case .online:
            guard let token = OnlineToken.value else { throw ReadingError.noToken }
            return try await OnlineReader(token: token).read(lines)
        case .automatic, .device: return lines.map { _ in "" }
        }
        let assistant = try await AssistantDesk.first(of: [kind]).assistant
        do {
            return try await assistant.read(lines.map { InkPicture.strip($0, widest: 1600).png })
        } catch {
            AssistantDesk.forget(kind)
            throw error
        }
    }

    @Sendable
    private static func readLocally(_ model: FormulaModel, _ strokes: [InkStroke], _ learned: LearnedSigns) async throws -> [ReadSign] {
        try await LoadedReader.shared.reader(model).read(strokes, learned: learned)
    }

    /// Sends "1+1" and says what went wrong, if anything did.
    package static func tryOnline() async throws {
        guard let token = OnlineToken.value else { throw ReadingError.noToken }
        let sum: [CGRect] = [
            CGRect(x: 0, y: 0, width: 0, height: 60), CGRect(x: 30, y: 30, width: 40, height: 0),
            CGRect(x: 50, y: 10, width: 0, height: 40), CGRect(x: 100, y: 0, width: 0, height: 60),
        ]
        let strokes = sum.compactMap { InkStroke(points: [CGPoint(x: $0.minX, y: $0.minY), CGPoint(x: $0.maxX, y: $0.maxY)]) }
        do {
            _ = try await OnlineReader(token: token).read([strokes])
        } catch let error as URLError where error.code != .timedOut {
            throw ReadingError.noInternet
        }
    }

    static func reason(_ error: any Error) -> String {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost: L("No internet, so it was read on this iPad.")
        case .timedOut: ReadingError.tooSlow.localizedDescription
        default: (error as? AssistantError)?.whileReading ?? error.localizedDescription
        }
    }

    /// Nobody on the network says how sure they are. Where the reader on this
    /// device saw a sign that looks the same, it is worth a look.
    func checked(_ online: [String], against own: [ReadSign]) -> [ReadSign] {
        var signs = learned.applied(to: online.map { ReadSign($0) })
        let seen = SignPairs(from: online, to: own.map(\.text)).replaced.map { (place: $0.old, other: own[$0.new].text) }
        for (place, other) in seen where Lookalikes.isPair(signs[place].text, other) {
            signs[place].sureness = min(signs[place].sureness, 0.6)
            signs[place].others.append(other)
        }
        return TeXSigns.repaired(signs)
    }
}

extension RowPart {
    @MainActor
    static func split(_ found: WordReader.Found, strokes: [InkStroke], languages: [String]) -> [RowPart] {
        // Without the place of every word there is only the whole row.
        let words = found.words.count == found.text.split(whereSeparator: \.isWhitespace).count
            ? found.words : [Word(text: found.text, rect: strokes.bounds)]
        let boxes = strokes.map(\.bounds), isWord = KnownWords.check(languages)
        return split(TornWords.joined(words, strokes: boxes, isWord: isWord), strokes: boxes, isWord: isWord)
    }
}

/// Asks the dictionaries of the system.
package enum KnownWords {
    @MainActor
    package static func check(_ languages: [String] = ReaderSettings.current.languages.codes) -> (String) -> Bool {
        let checker = UITextChecker()
        let known = UITextChecker.availableLanguages
        let codes = languages.compactMap { code in known.first { $0.replacing("_", with: "-") == code } ?? known.first { $0.prefix(2) == code.prefix(2) } }
        return { word in
            codes.isEmpty ? word.count > 3 : codes.contains { code in
                let range = NSRange(location: 0, length: word.utf16.count)
                return checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: code).location == NSNotFound
            }
        }
    }
}
