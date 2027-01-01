//
//  FormulaWriting.swift
//  BrowseFeature
//

package import Foundation
import Handwriting
package import Observation
package import PencilKit
import Theme
import UIKit

/// One formula in the window: which way it is written, what is on the paper,
/// and what was read there.
@Observable @MainActor
package final class FormulaWriting {
    package enum Way: String {
        case hand, keys

        /// On an iPad the pen is at hand. The way that was used last wins, but
        /// writing that is there can be changed, and so can a formula without.
        static func first(for tex: String, hasInk: Bool = false, last: String?, isPad: Bool) -> Way {
            if hasInk { return .hand }
            guard tex.allSatisfy(\.isWhitespace) else { return .keys }
            return last.flatMap(Way.init) ?? (isPad ? .hand : .keys)
        }
    }

    package var way: Way { didSet { UserDefaults.standard.set(way.rawValue, forKey: Self.lastKey) } }
    let tools = WritingTools()
    private(set) var ink: PKDrawing
    /// What was read, with the signs that someone chose instead.
    private(set) var line: ReadLine?
    /// Formulas of the cards that it could be.
    private(set) var guesses: [String] = []
    private(set) var problem: String?
    /// Counts what happened to the paper, and up to where it was read.
    private(set) var change = 0
    private var lastRead = 0
    private var reading = 0

    private static let lastKey = "formula.way"
    /// How long the pen rests before the app reads.
    private static let rest = Duration.milliseconds(800)

    /// - Parameter ink: the writing behind the formula. Without it, the one
    ///   that was kept.
    package init(tex: String, ink: PKDrawing? = nil) {
        let own = ink.flatMap { $0.strokes.isEmpty ? nil : $0 } ?? WrittenFormulas.shared.ink(of: tex) ?? PKDrawing()
        self.ink = own
        way = .first(
            for: tex, hasInk: !own.strokes.isEmpty, last: UserDefaults.standard.string(forKey: Self.lastKey),
            isPad: UIDevice.current.userInterfaceIdiom == .pad
        )
    }

    /// Something was written or taken away that is not in the formula yet.
    package var isWaiting: Bool { change != lastRead }
    var isReading: Bool { isWaiting && reading == change }

    func changed(to new: PKDrawing) {
        ink = new
        change += 1
    }

    /// Reads the paper when the pen rests.
    /// - Returns: the new formula, or `nil` when it stays as it is.
    func read(with reader: WritingReader = WritingReader()) async -> String? {
        guard isWaiting else { return nil }
        let number = change
        guard !ink.strokes.isEmpty else {
            (line, guesses, problem, lastRead) = (nil, [], nil, number)
            return ""
        }
        try? await Task.sleep(for: Self.rest)
        await tools.rests(share: 0)
        guard !Task.isCancelled, number == change else { return nil }
        reading = number
        do {
            let new = try await reader.read(ReadLine(strokes: InkStroke.strokes(of: ink.strokes)), as: .formula)
            // Someone writes on: the next answer has it all.
            guard number == change else { return nil }
            lastRead = number
            problem = new.isEmpty ? L("Nothing was found. Write it a little larger.") : nil
            guard !new.isEmpty else { return nil }
            line = new
            guesses = ReaderSettings.suggestsCardFormulas ? new.guesses(among: KnownFormulaStore.shared.formulas) : []
            return new.signs.tex
        } catch {
            guard number == change else { return nil }
            lastRead = number
            problem = error is CancellationError ? nil : error.localizedDescription
            return nil
        }
    }

    /// It is one of the formulas on the cards.
    func take(_ known: String) -> String {
        guesses = []
        line = line?.corrected(known)
        return line?.signs.tex ?? known
    }

    func choose(_ sign: String, at place: Int) -> String? {
        line?.signs[place] = ReadSign(sign)
        return line?.signs.tex
    }

    /// Someone takes the formula over. Its writing is there again the next
    /// time, and whatever was changed after the reading is a correction.
    package func keep(as tex: String) {
        guard !isWaiting, var line, !ink.strokes.isEmpty, !tex.allSatisfy(\.isWhitespace) else { return }
        try? WrittenFormulas.shared.keep(ink, as: tex)
        guard ReaderSettings.learns else { return }
        line.signs = TeXSigns.split(tex).map { ReadSign($0) }
        try? LearnedStore.shared.learn(from: line)
    }
}
