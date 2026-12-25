//
//  WritingReader.swift
//  Handwriting
//

package import CoreGraphics
package import Foundation
import Theme
import UIKit

/// One line of writing and what was read in it.
package struct ReadLine: Identifiable, Equatable, Sendable {
    package let id: UUID
    package let strokes: [InkStroke]
    /// Around the strokes, on the page.
    package let rect: CGRect
    package var kind: LineKind
    /// The line as words. Formulas can stand in them, between two "$".
    package var words: String
    /// The line as a formula.
    package var signs: [ReadSign]
    /// The signs before someone changed them.
    package var read: [ReadSign] = []

    package init(strokes: [InkStroke], kind: LineKind = .words, words: String = "", signs: [ReadSign] = []) {
        id = UUID()
        self.strokes = strokes
        rect = strokes.bounds
        self.kind = kind
        self.words = words
        self.signs = signs
        read = signs
    }

    package var isEmpty: Bool { kind == .words ? words.allSatisfy(\.isWhitespace) : signs.isEmpty }
}

/// Everything that was read in one go.
package struct Reading: Equatable, Sendable {
    package enum Source: Equatable, Sendable {
        case online(seconds: Double)
        case onDevice(FormulaModel)
        /// Only words, or nothing at all.
        case words
    }

    package var lines: [ReadLine]
    package var source: Source
    /// Why the online reader was not used although it should have been.
    package var problem: String?
    /// The online reader is still at work.
    package var isWaiting = false
}

/// Turns writing into lines of words and formulas with the readers that
/// someone chose.
package struct WritingReader: Sendable {
    package var settings: ReaderSettings
    package var learned: LearnedSigns

    package init(settings: ReaderSettings = .current, learned: LearnedSigns = LearnedStore.shared.signs) {
        self.settings = settings
        self.learned = learned
    }

    /// First what this device reads, a moment later the better answer of the
    /// online reader.
    package func read(_ strokes: [InkStroke], onChange: (Reading) async -> Void) async throws {
        var lines: [ReadLine] = []
        for strokes in InkLines.split(strokes) {
            let words = (try? await WordReader.read(strokes, languages: settings.languages.codes)) ?? WordReader.Found()
            let kind = await LineKind.guess(words.text, languages: settings.languages.codes)
            lines.append(ReadLine(strokes: strokes, kind: kind, words: kind == .words ? words.text : ""))
        }
        try await readFormulas(in: lines, onChange: onChange)
    }

    /// Lines that someone calls a formula or words after all.
    package func read(_ line: ReadLine, as kind: LineKind) async throws -> ReadLine {
        var new = line
        new.kind = kind
        switch kind {
        case .words where new.words.isEmpty:
            new.words = try await WordReader.read(line.strokes, languages: settings.languages.codes).text
        case .formula where new.signs.isEmpty:
            try await readFormulas(in: [new]) { reading in new = reading.lines[0] }
        default: break
        }
        return new
    }

    private func readFormulas(in lines: [ReadLine], onChange: (Reading) async -> Void) async throws {
        let formulas = lines.indices.filter { lines[$0].kind == .formula && lines[$0].signs.isEmpty }
        guard !formulas.isEmpty else { return await onChange(Reading(lines: lines, source: .words)) }
        var reading = Reading(lines: lines, source: .onDevice(settings.model))
        let token = settings.place == .device ? nil : OnlineToken.value
        var noModel: (any Error)?
        do {
            for place in formulas {
                let signs = learned.applied(to: try await LoadedReader.shared.reader(settings.model).read(lines[place].strokes, learned: learned))
                reading.lines[place].signs = signs
                reading.lines[place].read = signs
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            noModel = error
        }
        guard let token else {
            if settings.place == .online { reading.problem = ReadingError.noToken.localizedDescription }
            if let noModel { throw settings.place == .device ? noModel : ReadingError.noToken }
            return await onChange(reading)
        }
        reading.isWaiting = true
        await onChange(reading)
        let start = Date.now
        do {
            let found = try await OnlineReader(token: token).read(formulas.map { lines[$0].strokes })
            for (place, tex) in zip(formulas, found) where !tex.isEmpty {
                let signs = checked(TeXSigns.split(tex), against: reading.lines[place].signs)
                reading.lines[place].signs = signs
                reading.lines[place].read = signs
            }
            reading.source = .online(seconds: Date.now.timeIntervalSince(start))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if noModel != nil { throw error }
            reading.problem = Self.reason(error)
        }
        reading.isWaiting = false
        await onChange(reading)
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
        default: error.localizedDescription
        }
    }

    /// The online reader does not say how sure it is. Where the reader on this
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

extension LineKind {
    /// Asks the dictionaries of the system.
    @MainActor
    static func guess(_ text: String, languages: [String]) -> LineKind {
        let checker = UITextChecker()
        let known = UITextChecker.availableLanguages
        let codes = languages.compactMap { code in known.first { $0.replacing("_", with: "-") == code } ?? known.first { $0.prefix(2) == code.prefix(2) } }
        return guess(text) { word in
            codes.isEmpty ? word.count > 3 : codes.contains { code in
                let range = NSRange(location: 0, length: word.utf16.count)
                return checker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: code).location == NSNotFound
            }
        }
    }
}
