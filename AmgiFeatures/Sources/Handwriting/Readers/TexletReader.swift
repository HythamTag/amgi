//
//  TexletReader.swift
//  Handwriting
//

import CoreGraphics
import CoreML
import Dispatch
import Foundation

/// TeXlet, a small reader that knows handwriting. It says one sign at a time
/// and how likely every other sign would be.
///
/// Three pictures of the same writing with thin, usual and thick lines are read
/// together: that is right more often than any of them alone.
actor TexletReader: FormulaReader {
    nonisolated var unownedExecutor: UnownedSerialExecutor { ReadingThreads.formulas.asUnownedSerialExecutor() }

    private static let lines: [CGFloat] = [2.5, 4.5, 7.5]
    static let square = InkPicture.Square(side: 384, around: 0, isCentred: true)

    private let encoder: PictureEncoder
    private let writer: SignWriter
    private let known: [String]

    /// The numbers are those of `scripts/readers/texlet_to_coreml.py`.
    init(folder: URL) throws {
        encoder = try PictureEncoder(
            folder.appending(path: "texlet_enc.mlmodelc"), light: PictureEncoder.Light(mean: 0.7931, spread: 0.1738), units: .cpuAndNeuralEngine
        )
        writer = try SignWriter(
            folder.appending(path: "texlet_dec.mlmodelc"), memory: SignWriter.Memory(layers: 4, heads: 16, length: 384, head: 24)
        )
        known = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appending(path: "texlet_signs.json")))
    }

    func read(_ strokes: [InkStroke], learned: LearnedSigns) throws -> [ReadSign] {
        guard !strokes.isEmpty else { return [] }
        var signs = SignDecoder(known: known, learned: learned)
        try writer(Self.lines.map { try encoder(InkPicture.square(strokes, line: $0, for: Self.square)) }, into: &signs)
        return TeXSigns.repaired(TeXSigns.grouped(signs.signs))
    }
}
