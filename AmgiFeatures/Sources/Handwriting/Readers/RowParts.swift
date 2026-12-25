//
//  RowParts.swift
//  Handwriting
//

import CoreGraphics
import Foundation

/// A row can have words and formulas beside each other, such as
/// "where α = 1/n is the step size". Each kind has a reader of its own.
struct RowPart: Equatable, Sendable {
    /// One of the words that were read, with its place on the paper.
    struct Word: Equatable, Sendable {
        var text: String
        var rect: CGRect
    }

    var kind: LineKind
    var words: String
    /// Which strokes of the row, from left to right.
    var strokes: [Int]

    /// - Parameter words: the row read as words, from left to right.
    static func split(_ words: [Word], strokes: [CGRect], isWord: (String) -> Bool) -> [RowPart] {
        let text = words.map(\.text).joined(separator: " ")
        let whole = RowPart(kind: LineKind.guess(text, isWord: isWord), words: text, strokes: Array(strokes.indices))
        var marks = words.map { Mark($0.text, isWord: isWord) }
        settle(&marks)
        // Two letters that happen to be a word don't make a sentence.
        let hasWords = zip(marks, words).contains { $0 == .word && $1.text.count(where: \.isLetter) > 2 }
        guard hasWords, marks.contains(.sign) else {
            // Nothing looks like a formula in it.
            return hasWords && !marks.contains(.sign) ? [RowPart(kind: .words, words: text, strokes: whole.strokes)] : [whole]
        }

        var runs: [(isFormula: Bool, words: Range<Int>)] = []
        for (number, mark) in marks.enumerated() {
            if let last = runs.last, last.isFormula == (mark == .sign) {
                runs[runs.count - 1].words = last.words.lowerBound..<(number + 1)
            } else {
                runs.append((mark == .sign, number..<(number + 1)))
            }
        }
        let letter = InkLines.letterHeight(of: strokes)
        let ends = zip(runs, runs.dropFirst()).map { left, right in
            cut(between: words[left.words.upperBound - 1].rect.maxX, words[right.words.lowerBound].rect.minX, strokes, letter: letter)
        }
        var parts = runs.map { run in
            RowPart(kind: run.isFormula ? .formula : .words, words: run.isFormula ? "" : words[run.words].map(\.text).joined(separator: " "), strokes: [])
        }
        for (number, stroke) in strokes.enumerated() { parts[ends.count { $0 <= stroke.midX }].strokes.append(number) }
        // Without ink on both sides of a cut the places were wrong.
        return parts.allSatisfy { !$0.strokes.isEmpty } ? parts : [whole]
    }

    // MARK: Words and signs

    private enum Mark {
        /// `open` goes with its neighbours: "3 steps", but "n = 3".
        case word, sign, relation, open

        init(_ text: String, isWord: (String) -> Bool) {
            let core = text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?\"'“”‘’"))
            let letters = core.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            guard !core.isEmpty else {
                self = .open
                return
            }
            if core.allSatisfy({ LineKind.mathSigns.contains($0) || $0 == "-" }) {
                self = .relation
            } else if core.contains(where: { LineKind.mathSigns.contains($0) || $0.isGreek }) || LineKind.functions.contains(letters.lowercased()) {
                self = .sign
            } else if core.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }) {
                self = .open
            } else if letters.allSatisfy({ $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" }) {
                let isShort = letters.count { $0.isLetter } < 4
                if letters.count == 1 {
                    self = ["a", "I"].contains(letters) ? .open : .sign
                } else if isWord(letters) || !isShort || letters.allSatisfy(\.isUppercase) {
                    // "TD" and "MDP" are words too, and so are new ones.
                    self = .word
                } else {
                    self = .sign
                }
            } else {
                self = letters.first?.isNumber == true || letters.contains("(") || letters.contains("[") ? .sign : isWord(letters) ? .word : .sign
            }
        }
    }

    /// Until every mark is a word or a sign.
    private static func settle(_ marks: inout [Mark]) {
        // A dash between two words is no minus.
        for number in marks.indices where marks[number] == .relation {
            let around = [number - 1, number + 1].filter(marks.indices.contains).map { marks[$0] }
            if around.allSatisfy({ $0 == .word }) { marks[number] = .word }
        }
        var isDone = false
        while !isDone {
            isDone = true
            for number in marks.indices where marks[number] == .open {
                let around = [number - 1, number + 1].filter(marks.indices.contains)
                guard around.contains(where: { marks[$0] == .relation }) else { continue }
                marks[number] = .sign
                isDone = false
            }
        }
        for number in marks.indices { marks[number] = marks[number] == .relation ? .sign : marks[number] == .open ? .word : marks[number] }
    }

    /// The places of words are only about right, so the cut goes into the
    /// nearest hole in the ink.
    private static func cut(between left: CGFloat, _ right: CGFloat, _ strokes: [CGRect], letter: CGFloat) -> CGFloat {
        let wanted = (left + right) / 2
        var end = -CGFloat.infinity, best: (place: CGFloat, cost: CGFloat)?
        for stroke in strokes.sorted(by: { $0.minX < $1.minX }) {
            let hole = stroke.minX - end
            if hole > 0, end > -.infinity {
                let place = (stroke.minX + end) / 2, away = abs(place - wanted)
                // A wide hole may be a little farther away.
                let cost = away - min(hole, letter * 1.5)
                if away < letter * 2, best.map({ cost < $0.cost }) ?? true { best = (place, cost) }
            }
            end = max(end, stroke.maxX)
        }
        return best?.place ?? wanted
    }
}

private extension Character {
    var isGreek: Bool { unicodeScalars.allSatisfy { (0x370...0x3FF).contains($0.value) } }
}
