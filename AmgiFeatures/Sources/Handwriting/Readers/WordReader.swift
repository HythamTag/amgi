//
//  WordReader.swift
//  Handwriting
//

package import CoreGraphics
import Foundation
import Vision

/// Reads a line as words. Apple's own reader does it, always on this device.
enum WordReader {
    struct Found: Equatable, Sendable {
        var text = ""
        /// From 0 to 1.
        var sureness = 0.0
        /// From left to right.
        var words: [RowPart.Word] = []
    }

    /// - Parameter names: words that no dictionary has, such as "Jacobian".
    static func read(_ strokes: [InkStroke], languages: [String], names: [String] = []) async throws -> Found {
        try await withTaskExecutorPreference(ReadingThreads.words) { try await found(strokes, languages, names) }
    }

    @concurrent
    private static func found(_ strokes: [InkStroke], _ languages: [String], _ names: [String]) async throws -> Found {
        try Task.checkCancellation()
        let picture = InkPicture.strip(strokes)
        guard let image = picture.image else { return Found() }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        request.customWords = names
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        // One line can be found in parts.
        let parts = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first }
        guard !parts.isEmpty else { return Found() }
        return Found(
            text: parts.map(\.string).joined(separator: " "),
            sureness: parts.reduce(0) { $0 + Double($1.confidence) } / Double(parts.count),
            words: parts.flatMap { words(in: $0, picture, strokes) }
        )
    }

    private static func words(in part: VNRecognizedText, _ picture: InkPicture, _ strokes: [InkStroke]) -> [RowPart.Word] {
        part.string.split(whereSeparator: \.isWhitespace).compactMap { word in
            guard let box = try? part.boundingBox(for: word.startIndex..<word.endIndex)?.boundingBox else { return nil }
            // Vision counts from the lower edge.
            let place = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            return RowPart.Word(text: String(word), rect: picture.place(of: place, for: strokes))
        }
    }
}

package extension InkPicture {
    var image: CGImage? {
        let bytes = Data(pixels.map { UInt8(min(max($0, 0), 1) * 255) })
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}
