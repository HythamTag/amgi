//
//  TypedText+Words.swift
//  SubjectsFeature
//

import Foundation

extension TypedText {
    /// One word, or a formula.
    struct Word: Hashable, Sendable {
        var line: Int
        /// In UTF-16, without the sign of the line.
        var letters: Range<Int>
    }

    var allWords: [Word] {
        var words: [Word] = []
        for (number, line) in lines.enumerated() {
            var start: Int?, place = 0
            func end() {
                if let first = start { words.append(Word(line: number, letters: first..<place)) }
                start = nil
            }
            for sign in line.text {
                let next = place + sign.utf16.count
                if String(sign) == Stretch.formulaSign {
                    end()
                    words.append(Word(line: number, letters: place..<next))
                } else if sign.isWhitespace {
                    end()
                } else if start == nil {
                    start = place
                }
                place = next
            }
            end()
        }
        return words
    }

    func isFormula(_ word: Word) -> Bool {
        guard lines.indices.contains(word.line) else { return false }
        return lines[word.line].split(at: word.letters.upperBound).head.last?.formula != nil
    }

    /// Lines that lose all of their words go too.
    func without(_ gone: Set<Word>) -> TypedText {
        var new = self
        for word in gone.sorted(by: { ($0.line, $0.letters.lowerBound) > ($1.line, $1.letters.lowerBound) }) where lines.indices.contains(word.line) {
            let (head, rest) = new.lines[word.line].split(at: word.letters.lowerBound)
            var tail = Line(parts: rest).split(at: word.letters.count).tail
            // One space is enough between the words beside it.
            let isFirst = head.last?.text.last?.isWhitespace != false
            if isFirst, let next = tail.first, next.formula == nil, next.text.first?.isWhitespace == true { tail[0].text.removeFirst() }
            new.lines[word.line].parts = head + tail
        }
        for number in Set(gone.map(\.line)).sorted(by: >) where new.lines.indices.contains(number) {
            while let last = new.lines[number].parts.last, last.formula == nil, last.text.last?.isWhitespace != false {
                if last.text.isEmpty { new.lines[number].parts.removeLast() } else { new.lines[number].parts[new.lines[number].parts.count - 1].text.removeLast() }
            }
            new.lines[number].join()
            if new.lines[number].length == 0 { new.lines.remove(at: number) }
        }
        return new
    }
}
