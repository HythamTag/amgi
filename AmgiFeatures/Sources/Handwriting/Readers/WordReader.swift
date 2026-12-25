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
    }

    @concurrent
    static func read(_ strokes: [InkStroke], languages: [String]) async throws -> Found {
        guard let picture = InkPicture.strip(strokes).image else { return Found() }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        try VNImageRequestHandler(cgImage: picture).perform([request])
        // One line can be found in parts.
        let parts = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first }
        guard !parts.isEmpty else { return Found() }
        return Found(
            text: parts.map(\.string).joined(separator: " "),
            sureness: parts.reduce(0) { $0 + Double($1.confidence) } / Double(parts.count)
        )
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
