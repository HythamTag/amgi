//
//  ReadLine.swift
//  Handwriting
//

package import CoreGraphics
package import Foundation

/// One line of writing and what was read in it.
package struct ReadLine: Identifiable, Equatable, Sendable {
    package let id: UUID
    package let strokes: [InkStroke]
    /// Around the strokes, on the page.
    package let rect: CGRect
    package var kind: LineKind
    /// The line as words.
    package var words: String
    /// Reliability of the automatic reading, when the word reader reports it.
    package var wordConfidence: Double?
    /// The line as a formula.
    package var signs: [ReadSign]
    /// The signs before someone changed them.
    package var read: [ReadSign] = []
    /// It stands in the same row as the one before.
    package var isBeside = false

    package init(strokes: [InkStroke], kind: LineKind = .words, words: String = "", signs: [ReadSign] = [], isBeside: Bool = false) {
        id = UUID()
        self.strokes = strokes
        rect = strokes.bounds
        self.kind = kind
        self.words = words
        self.signs = signs
        read = signs
        self.isBeside = isBeside
    }

    package var isEmpty: Bool { kind == .words ? words.allSatisfy(\.isWhitespace) : signs.isEmpty }

    /// There is ink that the reader did not see.
    package var missesInk: Bool { kind == .formula && !signs.isEmpty && InkCheck.misses(signs, in: strokes) }

    /// It ends in the middle, such as "x + y =" or "V(s".
    package var isUnfinished: Bool { kind == .formula && signs.map(\.text).isUnfinished }
}

/// Everything that was read in one go.
package struct Reading: Equatable, Sendable {
    package enum Source: Equatable, Sendable {
        case online(ReaderSettings.Place)
        case onDevice(FormulaModel)
        /// Only words, or nothing at all.
        case words
    }

    package var lines: [ReadLine]
    package var source: Source
    /// Why nobody on the network read it although somebody should have.
    package var problem: String?
    /// Somebody on the network is still at work.
    package var isWaiting = false
    /// The configured helper currently reading uncertain formula lines.
    package var checking: ReaderSettings.Place?
}

package extension ReadLine {
    /// Itself, or the finished line with the same ink.
    func known(from lines: [ReadLine]) -> ReadLine {
        guard var line = lines.first(where: { $0.strokes == strokes && !$0.isEmpty }) else { return self }
        line.isBeside = isBeside
        return line
    }
}
