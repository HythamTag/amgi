//
//  SavedReading.swift
//  SubjectsFeature
//

import CoreGraphics
import Foundation
import Handwriting

/// What was read in the writing on one paper, with everything someone
/// changed. The ink stays the original: a row whose ink is another one now is
/// read again.
struct SavedReading: Codable, Equatable, Sendable {
    struct Row: Codable, Equatable, Sendable {
        /// The frame of every stroke, for finding it again.
        var strokes: [CGRect]
        var isFormula: Bool
        var words: String
        var signs: [ReadSign]
    }

    var rows: [Row] = []
    /// The paper shows the type and not the ink.
    var isShown = false

    init(lines: [ReadLine], isShown: Bool) {
        rows = lines.filter { !$0.isEmpty }.map {
            Row(strokes: $0.strokes.map(\.bounds), isFormula: $0.kind == .formula, words: $0.words, signs: $0.signs)
        }
        self.isShown = isShown
    }

    /// The rows whose ink is still there.
    func lines(in ink: [InkStroke]) -> [ReadLine] {
        rows.compactMap { row in
            var left = ink, strokes: [InkStroke] = []
            for frame in row.strokes {
                guard let place = left.firstIndex(where: { Self.isSame($0.bounds, frame) }) else { return nil }
                strokes.append(left.remove(at: place))
            }
            return strokes.isEmpty ? nil : ReadLine(strokes: strokes, kind: row.isFormula ? .formula : .words, words: row.words, signs: row.signs)
        }
    }

    /// A file keeps a place a little less exactly.
    private static func isSame(_ one: CGRect, _ other: CGRect) -> Bool {
        let gaps = [one.minX - other.minX, one.minY - other.minY, one.maxX - other.maxX, one.maxY - other.maxY]
        return gaps.allSatisfy { $0.magnitude < 0.6 }
    }
}

extension WritingFolder {
    static func typedFile(_ derivation: UUID) -> String { "typed-\(derivation.uuidString).json" }

    func reading(of derivation: UUID) -> SavedReading? {
        guard let data = try? Data(contentsOf: url.appending(path: Self.typedFile(derivation))) else { return nil }
        return try? JSONDecoder().decode(SavedReading.self, from: data)
    }

    /// `nil` forgets it. The ink is all that is needed to read it again.
    func save(_ reading: SavedReading?, of derivation: UUID) {
        let file = url.appending(path: Self.typedFile(derivation))
        guard let reading, let data = try? JSONEncoder().encode(reading) else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? data.write(to: file, options: .atomic)
    }
}
