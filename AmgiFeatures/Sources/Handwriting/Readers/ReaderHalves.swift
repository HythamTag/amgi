//
//  ReaderHalves.swift
//  Handwriting
//

import CoreML
import Foundation

/// The half of a reader that looks at a picture.
struct PictureEncoder {
    /// The mean and spread of the pictures that the reader learned from.
    struct Light: Sendable {
        var mean: Float
        var spread: Float
    }

    private let model: MLModel, light: Light

    init(_ url: URL, light: Light, units: MLComputeUnits) throws {
        model = try MLModel(contentsOf: url, configuration: .reader(units))
        self.light = light
    }

    /// All that the other half needs from the picture.
    func callAsFunction(_ picture: InkPicture) throws -> [String: MLMultiArray] {
        let image = try MLMultiArray.zeros([1, 1, picture.height, picture.width])
        image.set(picture.pixels.lazy.map { ($0 - light.mean) / light.spread }, at: 0)
        let found = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": image]))
        return try Dictionary(uniqueKeysWithValues: found.featureNames.map { name in
            guard let array = found.featureValue(for: name)?.multiArrayValue else { throw ReadingError.noModel }
            return (name, array)
        })
    }
}

/// The half of a reader that writes, one sign after the other.
struct SignWriter {
    /// What it remembers of every sign.
    struct Memory: Sendable {
        /// Two for each layer.
        var layers: Int
        var heads: Int
        /// The most signs of a formula.
        var length: Int
        var head: Int
    }

    private let model: MLModel, memory: Memory

    init(_ url: URL, memory: Memory) throws {
        model = try MLModel(contentsOf: url, configuration: .reader(.cpuOnly))
        self.memory = memory
    }

    /// - Parameter seen: several pictures of the same writing are read together.
    func callAsFunction(_ seen: [[String: MLMultiArray]], into signs: inout SignDecoder) throws {
        let pictures = try seen.map { (seen: $0, past: try MLMultiArray.zeros([memory.layers, memory.heads, memory.length, memory.head])) }
        let token = try MLMultiArray(shape: [1], dataType: .int32), position = try MLMultiArray(shape: [1], dataType: .int32)
        // What was not read yet is hidden. The last place is the sign itself.
        let mask = try MLMultiArray.zeros([1, 1, 1, memory.length + 1])
        mask.set(repeatElement(-10_000, count: memory.length), at: 0)
        token[0] = 0
        for place in 0..<memory.length {
            try Task.checkCancellation()
            position[0] = NSNumber(value: place)
            var scores: [[Float]] = []
            for picture in pictures {
                var input: [String: Any] = ["token": token, "position": position, "past": picture.past, "mask": mask]
                input.merge(picture.seen) { $1 }
                let found = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: input))
                guard let logits = found.featureValue(for: "logits")?.multiArrayValue, let new = found.featureValue(for: "new")?.multiArrayValue
                else { throw ReadingError.noModel }
                scores.append(logits.numbers)
                remember(new.numbers, in: picture.past, at: place)
            }
            guard let next = signs.add(scores) else { return }
            token[0] = NSNumber(value: next)
            mask.set(CollectionOfOne(0), at: place)
        }
    }

    /// Puts the numbers of one sign beside those of the signs before it.
    private func remember(_ new: [Float], in past: MLMultiArray, at place: Int) {
        for row in 0..<(memory.layers * memory.heads) {
            past.set(new[(row * memory.head)..<((row + 1) * memory.head)], at: (row * memory.length + place) * memory.head)
        }
    }
}

private extension MLModelConfiguration {
    static func reader(_ units: MLComputeUnits) -> MLModelConfiguration {
        let settings = MLModelConfiguration()
        #if targetEnvironment(simulator)
        settings.computeUnits = .cpuOnly
        #else
        settings.computeUnits = units
        #endif
        return settings
    }
}
