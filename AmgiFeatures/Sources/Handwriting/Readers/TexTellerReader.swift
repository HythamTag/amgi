//
//  TexTellerReader.swift
//  Handwriting
//

import CoreGraphics
import CoreML
import Dispatch
import Foundation

/// TexTeller 3, the best reader for handwriting that works without internet. It
/// writes LaTeX in pieces, which can hold several signs or a part of one.
actor TexTellerReader: FormulaReader {
    nonisolated var unownedExecutor: UnownedSerialExecutor { ReadingThreads.formulas.asUnownedSerialExecutor() }

    private static let lines: [CGFloat] = [5]
    private static let light = PictureEncoder.Light(mean: 0.9545467, spread: 0.15394445)
    /// It learned from pictures with the mean around the writing.
    static let square = InkPicture.Square(side: 448, around: light.mean, isCentred: false)

    private let encoder: PictureEncoder
    private let writer: SignWriter
    private let pieces: [String]

    /// The numbers are those of `scripts/readers/texteller_to_coreml.py`.
    init(folder: URL) throws {
        encoder = try PictureEncoder(folder.appending(path: "texteller_enc.mlmodelc"), light: Self.light, units: .cpuAndGPU)
        writer = try SignWriter(
            folder.appending(path: "texteller_dec.mlmodelc"), memory: SignWriter.Memory(layers: 24, heads: 16, length: 200, head: 64)
        )
        pieces = try JSONDecoder().decode([String].self, from: Data(contentsOf: folder.appending(path: "texteller_pieces.json")))
    }

    func read(_ strokes: [InkStroke], learned: LearnedSigns) throws -> [ReadSign] {
        guard !strokes.isEmpty else { return [] }
        var signs = SignDecoder(known: pieces, learned: learned)
        try writer(Self.lines.map { try encoder(InkPicture.square(strokes, line: $0, for: Self.square)) }, into: &signs)
        return TeXSigns.repaired(TeXSigns.signs(of: signs.signs))
    }
}
