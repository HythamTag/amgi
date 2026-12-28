//
//  StrokeWords.swift
//  Handwriting
//

import CoreGraphics
import Foundation
import PencilKit

/// Words read from the lines of the pencil themselves, by the reader that
/// Apple has in iPadOS 27. It knows how every letter was written, which a
/// picture of it does not show. It reads no formulas.
enum StrokeWords {
    /// About as large as people write on a sheet of A4, in points. The reader
    /// was made for that.
    static let letter: CGFloat = 12

    /// `nil` where there is no such reader, or when it reads nothing.
    @concurrent
    static func read(_ strokes: [InkStroke], languages: [String]) async -> String? {
        #if compiler(>=6.4)
        guard #available(iOS 27, macOS 27, *), !strokes.isEmpty else { return nil }
        return await StrokeReader.shared.read(drawing(of: strokes), languages: languages)
        #else
        return nil
        #endif
    }

    static func drawing(of strokes: [InkStroke]) -> PKDrawing {
        let area = strokes.bounds, height = InkLines.letterHeight(of: strokes.map(\.bounds)), factor = letter / max(height, 1)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        return PKDrawing(strokes: strokes.enumerated().map { number, stroke in
            // One after the other, as they were written.
            let points = stroke.points.enumerated().map { place, point in
                PKStrokePoint(
                    location: CGPoint(x: (point.x - area.minX) * factor + 40, y: (point.y - area.minY) * factor + 40),
                    timeOffset: Double(place) * 0.008, size: CGSize(width: 1.6, height: 1.6), opacity: 1, force: 1, azimuth: 0, altitude: 1
                )
            }
            return PKStroke(
                ink: PKInk(.pen, color: .black),
                path: PKStrokePath(controlPoints: points, creationDate: start.addingTimeInterval(Double(number) * 0.5))
            )
        })
    }
}

#if compiler(>=6.4)
/// One text after the other: the reader holds one drawing at a time.
@available(iOS 27, macOS 27, *)
private actor StrokeReader {
    static let shared = StrokeReader()

    private var readers: [[String]: PKStrokeRecognizer] = [:]
    private var turn: Task<String?, Never>?

    func read(_ drawing: PKDrawing, languages: [String]) async -> String? {
        guard let reader = reader(for: languages) else { return nil }
        let before = turn
        let mine = Task { () -> String? in
            _ = await before?.value
            await reader.updateDrawing(drawing)
            return await reader.recognizedText(strokeIDs: nil)
        }
        turn = mine
        let words = await mine.value?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words?.isEmpty == false ? words : nil
    }

    private func reader(for languages: [String]) -> PKStrokeRecognizer? {
        if let reader = readers[languages] { return reader }
        let known = Set(PKStrokeRecognizer.supportedLanguages.compactMap(\.languageCode))
        let wanted = languages.map { Locale.Language(identifier: $0) }.filter { $0.languageCode.map(known.contains) ?? false }
        guard !wanted.isEmpty else { return nil }
        let reader = PKStrokeRecognizer(preferredLanguages: wanted)
        readers[languages] = reader
        return reader
    }
}
#endif
