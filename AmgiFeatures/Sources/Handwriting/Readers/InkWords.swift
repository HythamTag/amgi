//
//  InkWords.swift
//  Handwriting
//

package import CoreGraphics
import Foundation
import Vision

/// The words of a whole page of handwriting, only to find it again. Apple's
/// own reader does it on this device, and nobody sees what it read.
package enum InkWords {
    package struct Line: Codable, Hashable, Sendable {
        /// What it says most likely, and what it could say too.
        package let texts: [String]
        /// On the paper.
        package let rect: CGRect

        package init(texts: [String], rect: CGRect) {
            self.texts = texts
            self.rect = rect
        }
    }

    /// Smaller letters than for typing: a page has many lines.
    private static let letter: CGFloat = 32
    /// A board can be as wide as a wall. Then it is read in pieces.
    private static let widest: CGFloat = 2600

    package static func read(_ strokes: [InkStroke], languages: [String]) async throws -> [Line] {
        try await withTaskExecutorPreference(ReadingThreads.pages) { try await found(strokes, languages) }
    }

    @concurrent
    private static func found(_ strokes: [InkStroke], _ languages: [String]) async throws -> [Line] {
        guard !strokes.isEmpty else { return [] }
        let area = strokes.map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        let height = InkLines.letterHeight(of: strokes.map(\.bounds)), room = widest / letter * height
        guard area.width > room || area.height > room else { return try lines(of: strokes, languages) }
        // Each stroke counts where its middle is.
        let tiles = Dictionary(grouping: strokes) { stroke in
            [Int((stroke.bounds.midX - area.minX) / room), Int((stroke.bounds.midY - area.minY) / room)]
        }
        var found: [Line] = []
        for key in tiles.keys.sorted(by: { ($0[1], $0[0]) < ($1[1], $1[0]) }) {
            try Task.checkCancellation()
            found += try lines(of: tiles[key] ?? [], languages)
        }
        return found
    }

    private static func lines(of strokes: [InkStroke], _ languages: [String]) throws -> [Line] {
        let picture = InkPicture.strip(strokes, letter: letter, widest: widest)
        guard let image = picture.image else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { found in
            let texts = found.topCandidates(3).map(\.string)
            guard !texts.isEmpty else { return nil }
            // Vision counts from the lower edge.
            let box = found.boundingBox, part = CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
            return Line(texts: texts, rect: picture.place(of: part, for: strokes, letter: letter, widest: widest))
        }
        .sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
    }
}
