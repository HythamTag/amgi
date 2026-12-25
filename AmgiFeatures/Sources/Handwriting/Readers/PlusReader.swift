//
//  PlusReader.swift
//  Handwriting
//

import CoreML
import Foundation

/// PP-FormulaNet plus-S. It says three pieces of LaTeX at a time, and only how
/// sure it is of them.
actor PlusReader: FormulaReader {
    private static let length = 513, step = 3, end = 2, width = 384

    private let encoder: PictureEncoder
    private let decoder: MLModel
    private let pieces: [String]
    private let words: Embedding

    private struct Pieces: Decodable { let pieces: [String] }

    init(folder: URL) throws {
        encoder = try PictureEncoder(folder.appending(path: "pp_formulanet_plus_s_enc.mlmodelc"))
        decoder = try MLModel(
            contentsOf: folder.appending(path: "pp_formulanet_plus_s_dec.mlmodelc"), configuration: PictureEncoder.settings(.cpuOnly)
        )
        pieces = try JSONDecoder().decode(Pieces.self, from: Data(contentsOf: folder.appending(path: "vocab_pieces.json"))).pieces
        words = try Embedding(Data(contentsOf: folder.appending(path: "embedding_q8.bin"), options: .mappedIfSafe))
    }

    func read(_ strokes: [InkStroke], learned: LearnedSigns) throws -> [ReadSign] {
        guard !strokes.isEmpty else { return [] }
        let seen = try encoder(InkPicture.square(strokes, line: 4.5))
        let past = try MLMultiArray.zeros([4, 16, Self.length, 24]), input = try MLMultiArray.zeros([1, Self.step, Self.width])
        let mask = try MLMultiArray.zeros([1, 1, 1, Self.length + Self.step])
        mask.set(repeatElement(-10_000, count: Self.length), at: 0)
        var tokens = [Int](repeating: 0, count: Self.step), text: [(piece: String, sureness: Double)] = [], given: [Int] = []
        for place in stride(from: 0, through: Self.length - Self.step, by: Self.step) {
            try Task.checkCancellation()
            for (number, token) in tokens.enumerated() { input.set(words.row(token, at: place + number), at: number * Self.width) }
            var all: [String: Any] = ["inputs_embeds": input, "past_kv": past, "causal_mask": mask]
            all.merge(seen) { $1 }
            let found = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: all))
            guard let next = found.featureValue(for: "next_tokens")?.multiArrayValue?.numbers,
                  let sure = found.featureValue(for: "token_probs")?.multiArrayValue?.numbers,
                  let new = found.featureValue(for: "new_kv")?.multiArrayValue else { throw ReadingError.noModel }
            remember(new.numbers, in: past, at: place, count: Self.step, length: Self.length)
            mask.set(repeatElement(0, count: Self.step), at: place)
            tokens = next.map { Int($0) }
            for (token, sureness) in zip(tokens.prefix { $0 != Self.end }, sure) where pieces.indices.contains(token) {
                text.append((pieces[token], Double(sureness)))
            }
            given += tokens
            // The same twelve signs four times: it is lost.
            let last = given.suffix(48)
            if tokens.contains(Self.end) || (last.count == 48 && zip(last, last.dropFirst(12)).allSatisfy({ $0 == $1 })) { break }
        }
        return TeXSigns.repaired(Self.signs(text))
    }

    /// Pieces can hold several signs, and one sign several pieces.
    static func signs(_ text: [(piece: String, sureness: Double)]) -> [ReadSign] {
        // "Ġ" is a space in front of a piece.
        let letters = text.flatMap { one in one.piece.replacing("Ġ", with: " ").replacing("Ċ", with: " ").map { ($0, one.sureness) } }
        var rest = letters.filter { !$0.0.isWhitespace }[...]
        return TeXSigns.split(String(letters.map(\.0))).map { sign in
            let own = rest.prefix(sign.count { !$0.isWhitespace })
            rest = rest.dropFirst(own.count)
            return ReadSign(sign, sureness: own.map(\.1).min() ?? 1)
        }
    }
}

/// The numbers for each piece, kept apart from the model to save memory. The
/// layout of the file is described beside the model.
struct Embedding {
    private static let pieces = 50_000, width = 384, places = 1029, start = 20

    private let data: Data

    init(_ data: Data) throws {
        guard data.count >= Self.start + Self.pieces * 2 + Self.pieces * Self.width + Self.places * Self.width * 2, data.prefix(4) == Data("FMEM".utf8)
        else { throw ReadingError.noModel }
        self.data = data
    }

    /// Of one piece at one place of the formula.
    func row(_ piece: Int, at place: Int) -> [Float] {
        let piece = min(max(piece, 0), Self.pieces - 1), place = min(max(place + 2, 0), Self.places - 1)
        let factor = half(Self.start + piece * 2)
        let numbers = Self.start + Self.pieces * 2 + piece * Self.width
        let places = Self.start + Self.pieces * 2 + Self.pieces * Self.width + place * Self.width * 2
        return (0..<Self.width).map { column in
            Float(Int8(bitPattern: data[data.startIndex + numbers + column])) * factor + half(places + column * 2)
        }
    }

    private func half(_ place: Int) -> Float {
        let place = data.startIndex + place
        return Float(Float16(bitPattern: UInt16(data[place]) | UInt16(data[place + 1]) << 8))
    }
}
