//
//  SignFixes.swift
//  Handwriting
//

import Foundation

/// Signs that someone chose while they were still writing. The same writing
/// keeps them, also when more of it comes and it is read once more.
package struct SignFixes: Sendable {
    private struct Fix {
        var strokes: Set<InkStroke>
        /// All signs of the line before.
        var before: [String]
        var place: Int
        var sign: ReadSign

        /// The same, for a reader that sees the chosen sign.
        var read: Self {
            var new = self
            new.before[place] = sign.text
            return new
        }
    }

    private var all: [Fix] = []
    private static let most = 40

    package init() {}

    /// - Returns: the line with this sign, or `nil` when it has no such place.
    package mutating func choose(_ text: String, at place: Int, in line: ReadLine) -> ReadLine? {
        guard line.signs.indices.contains(place) else { return nil }
        let old = line.signs[place]
        let sign = ReadSign(text, others: ([old.text] + old.choices).filter { $0 != text })
        all.append(Fix(strokes: Set(line.strokes), before: line.signs.map(\.text), place: place, sign: sign))
        all = all.suffix(Self.most)
        var new = line
        new.signs[place] = sign
        return new
    }

    /// - Parameter lines: as they were read, without any of these.
    package func applied(to lines: [ReadLine]) -> [ReadLine] {
        guard !all.isEmpty else { return lines }
        return lines.map { line in
            guard line.kind == .formula, !line.signs.isEmpty else { return line }
            var line = line
            let strokes = Set(line.strokes)
            // Most of its writing is still there.
            for fix in all where fix.strokes.count(where: strokes.contains) * 2 > fix.strokes.count {
                let signs = line.signs.map(\.text)
                // The reader learned from it, so it can read the chosen sign by
                // itself now. It is still not sure, but someone was.
                if let place = Self.place(of: fix, in: signs) ?? Self.place(of: fix.read, in: signs) { line.signs[place] = fix.sign }
            }
            return line
        }
    }

    /// Where the same sign is now: more can have come behind it or before it.
    private static func place(of fix: Fix, in signs: [String]) -> Int? {
        let start = fix.before[...fix.place], end = fix.before[fix.place...]
        if signs.starts(with: start) { return fix.place }
        if signs.count >= end.count, signs.suffix(end.count).elementsEqual(end) { return signs.count - end.count }
        // Something else changed on both sides. Then a sign beside it has to be
        // the same.
        let text = fix.before[fix.place], places = signs.indices.filter { signs[$0] == text }
        guard places.count == 1, let place = places.first, fix.before.count(where: { $0 == text }) == 1 else { return nil }
        func isSame(_ step: Int) -> Bool {
            signs.indices.contains(place + step) && fix.before.indices.contains(fix.place + step) && signs[place + step] == fix.before[fix.place + step]
        }
        return isSame(-1) || isSame(1) ? place : nil
    }
}
