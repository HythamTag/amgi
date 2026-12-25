//
//  TexletReader.swift
//  Handwriting
//

import CoreML
import Foundation

/// TeXlet, a small reader that knows handwriting. It says one sign at a time
/// and how likely every other sign would be.
///
/// Three pictures of the same writing with thin, usual and thick lines are read
/// together: that is right more often than any of them alone.
actor TexletReader: FormulaReader {
    private static let lines: [CGFloat] = [2.5, 4.5, 7.5]
    /// As in `scripts/readers/texlet_to_coreml.py`.
    private static let length = 384, heads = 16, head = 24, layers = 4

    private let encoder: PictureEncoder
    private let decoder: MLModel
    private let known: [String]

    init(folder: URL) throws {
        encoder = try PictureEncoder(folder.appending(path: "texlet_enc.mlmodelc"))
        decoder = try MLModel(contentsOf: folder.appending(path: "texlet_dec.mlmodelc"), configuration: PictureEncoder.settings(.cpuOnly))
        known = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appending(path: "texlet_signs.json")))
    }

    func read(_ strokes: [InkStroke], learned: LearnedSigns) throws -> [ReadSign] {
        guard !strokes.isEmpty else { return [] }
        let pictures = try Self.lines.map { line in
            (seen: try encoder(InkPicture.square(strokes, line: line)), past: try MLMultiArray.zeros([Self.layers, Self.heads, Self.length, Self.head]))
        }
        let token = try MLMultiArray(shape: [1], dataType: .int32), position = try MLMultiArray(shape: [1], dataType: .int32)
        // What was not read yet is hidden. The last place is the sign itself.
        let mask = try MLMultiArray.zeros([1, 1, 1, Self.length + 1])
        mask.set(repeatElement(-10_000, count: Self.length), at: 0)
        token[0] = 0
        var signs = SignDecoder(known: known, learned: learned)
        for place in 0..<Self.length {
            try Task.checkCancellation()
            position[0] = NSNumber(value: place)
            var scores: [[Float]] = []
            for picture in pictures {
                var input: [String: Any] = ["token": token, "position": position, "past": picture.past, "mask": mask]
                input.merge(picture.seen) { $1 }
                let found = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: input))
                guard let logits = found.featureValue(for: "logits")?.multiArrayValue, let new = found.featureValue(for: "new")?.multiArrayValue
                else { throw ReadingError.noModel }
                scores.append(logits.numbers)
                remember(new.numbers, in: picture.past, at: place, count: 1, length: Self.length)
            }
            guard let next = signs.add(scores) else { break }
            token[0] = NSNumber(value: next)
            mask.set(CollectionOfOne(0), at: place)
        }
        return TeXSigns.repaired(TeXSigns.grouped(signs.signs))
    }
}

/// Puts `count` new places of `[4, 16, count, 24]` into `[4, 16, length, 24]`.
func remember(_ new: [Float], in past: MLMultiArray, at place: Int, count: Int, length: Int) {
    let head = 24, rows = 4 * 16
    for row in 0..<rows {
        past.set(new[(row * count * head)..<((row + 1) * count * head)], at: (row * length + place) * head)
    }
}
