//
//  FormulaReader.swift
//  Handwriting
//

import CoreML
import Foundation
import Theme

/// Reads one line of handwriting as a formula, on this iPad.
protocol FormulaReader: Actor {
    func read(_ strokes: [InkStroke], learned: LearnedSigns) throws -> [ReadSign]
}

/// The readers that come with the app. They are large, so one stays in memory
/// only while someone turns writing into type.
package enum FormulaModel: String, CaseIterable, Codable, Identifiable, Sendable {
    case texlet, plus

    package var id: String { rawValue }

    package var name: String {
        switch self {
        case .texlet: "TeXlet"
        case .plus: "PP-FormulaNet plus-S"
        }
    }

    package var about: String {
        switch self {
        case .texlet: L("Best with handwriting. Light and fast.")
        case .plus: L("Made for printed formulas. Weaker with handwriting.")
        }
    }

    private var files: [String] {
        switch self {
        case .texlet: ["texlet_enc.mlmodelc", "texlet_dec.mlmodelc", "texlet_signs.json"]
        case .plus: ["pp_formulanet_plus_s_enc.mlmodelc", "pp_formulanet_plus_s_dec.mlmodelc", "vocab_pieces.json", "embedding_q8.bin"]
        }
    }

    static let folder = Bundle.main.resourceURL?.appending(path: "Readers")

    /// A build without the models still works, with the online reader alone.
    package var isHere: Bool {
        guard let folder = Self.folder else { return false }
        return files.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
    }

    /// In bytes.
    package var size: Int64 {
        guard let folder = Self.folder else { return 0 }
        return files.reduce(0) { $0 + Self.size(of: folder.appending(path: $1)) }
    }

    private static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        if let own = try? url.resourceValues(forKeys: keys), own.isRegularFile == true { return Int64(own.fileSize ?? 0) }
        let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        var sum: Int64 = 0
        while let file = inside?.nextObject() as? URL { sum += Int64((try? file.resourceValues(forKeys: keys))?.fileSize ?? 0) }
        return sum
    }

    func load() throws -> any FormulaReader {
        guard isHere, let folder = Self.folder else { throw ReadingError.noModel }
        return switch self {
        case .texlet: try TexletReader(folder: folder)
        case .plus: try PlusReader(folder: folder)
        }
    }
}

/// Keeps the reader that was used last for a while.
actor LoadedReader {
    static let shared = LoadedReader()

    private var loaded: (model: FormulaModel, reader: any FormulaReader)?
    private var leaving: Task<Void, Never>?

    func reader(_ model: FormulaModel) throws -> any FormulaReader {
        leaving?.cancel()
        leaving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(180))
            if !Task.isCancelled { await self?.unload() }
        }
        if let loaded, loaded.model == model { return loaded.reader }
        loaded = nil
        let reader = try model.load()
        loaded = (model, reader)
        return reader
    }

    private func unload() { loaded = nil }
}

package enum ReadingError: LocalizedError, Equatable {
    case noModel, noToken, notConnected, wrongToken, tooMuch, tooSlow, badAnswer, noInternet

    package var errorDescription: String? {
        switch self {
        case .noModel: L("This version of the app has no reader for formulas in it. Use the online reader.")
        case .noToken: L("The online reader needs your token. You can put it in under Settings → Turn Into Type.")
        case .notConnected: L("This reader is not set up yet, so this iPad read it. You can do that under Settings → Turn Into Type.")
        case .wrongToken: L("The online reader does not know your token. Check it under Settings → Turn Into Type.")
        case .tooMuch: L("The online reader has no more free pages for today.")
        case .tooSlow: L("The online reader took too long.")
        case .badAnswer: L("The online reader sent something that can't be read.")
        case .noInternet: L("There is no internet right now.")
        }
    }
}

// MARK: Numbers for Core ML

extension MLMultiArray {
    static func zeros(_ shape: [Int]) throws -> MLMultiArray {
        let array = try MLMultiArray(shape: shape.map { NSNumber(value: $0) }, dataType: .float16)
        unsafe array.withUnsafeMutableBytes { bytes, _ in _ = unsafe bytes.initializeMemory(as: UInt8.self, repeating: 0) }
        return array
    }

    /// Row by row, however Core ML keeps them.
    var numbers: [Float] {
        switch dataType {
        case .int32: MLShapedArray<Int32>(self).scalars.map(Float.init)
        case .float16: MLShapedArray<Float16>(self).scalars.map(Float.init)
        default: MLShapedArray<Float>(converting: self).scalars
        }
    }

    /// `values` go one after the other to `place`. Only for arrays from `zeros`.
    func set(_ values: some Collection<Float>, at place: Int) {
        unsafe withUnsafeMutableBytes { bytes, _ in
            let all = unsafe bytes.bindMemory(to: Float16.self)
            for (number, value) in values.enumerated() { unsafe all[place + number] = Float16(value) }
        }
    }
}

/// The part that both readers share: one picture in, and what it knows about
/// it out. The second half asks for that again and again.
struct PictureEncoder {
    static let outputs = ["cross_k_0", "cross_v_0", "cross_k_1", "cross_v_1"]
    /// The mean and spread of the pictures that the readers learned from.
    private static let mean: Float = 0.7931, spread: Float = 0.1738

    let model: MLModel

    init(_ url: URL) throws {
        model = try MLModel(contentsOf: url, configuration: Self.settings(.cpuAndNeuralEngine))
    }

    static func settings(_ units: MLComputeUnits) -> MLModelConfiguration {
        let settings = MLModelConfiguration()
        #if targetEnvironment(simulator)
        settings.computeUnits = .cpuOnly
        #else
        settings.computeUnits = units
        #endif
        return settings
    }

    func callAsFunction(_ picture: InkPicture) throws -> [String: MLMultiArray] {
        let image = try MLMultiArray.zeros([1, 1, InkPicture.side, InkPicture.side])
        image.set(picture.pixels.lazy.map { ($0 - Self.mean) / Self.spread }, at: 0)
        let found = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": image]))
        return try Dictionary(uniqueKeysWithValues: Self.outputs.map { name in
            guard let array = found.featureValue(for: name)?.multiArrayValue else { throw ReadingError.noModel }
            return (name, array)
        })
    }
}
