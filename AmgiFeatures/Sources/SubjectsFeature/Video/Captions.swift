//
//  Captions.swift
//  SubjectsFeature
//

import Foundation

/// What was said in a video, from an SRT or VTT file.
struct Captions: Equatable, Sendable {
    struct Line: Identifiable, Equatable, Sendable {
        /// Two can start in the same second.
        var id = 0
        let start: Double
        var end: Double
        var text: String
    }

    struct WordHighlight: Equatable, Sendable {
        let before: String
        let word: String
        let after: String
    }

    private struct WordTiming: Equatable, Sendable {
        let start: Double
        let end: Double
    }

    private struct TimedCue {
        let line: Line
        let words: [WordTiming]
    }

    let lines: [Line]
    private let cues: [Line]
    private let wordTimings: [[WordTiming]]
    private let cueEnds: [Double]

    var hasCues: Bool { !cues.isEmpty }

    init(_ data: Data) {
        let hasUTF16Marker = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        let utf16 = hasUTF16Marker ? String(data: data, encoding: .utf16) : nil
        self.init(utf16 ?? String(decoding: data, as: UTF8.self))
    }

    init(_ file: String = "") {
        let parsed = Self.pieces(of: file)
        let cues = parsed.map(\.line)
        self.cues = cues
        wordTimings = parsed.map(\.words)
        var latestEnd = -Double.infinity
        cueEnds = cues.map {
            latestEnd = max(latestEnd, $0.end)
            return latestEnd
        }
        lines = Self.sentences(from: cues)
    }

    /// Keep the last spoken sentence selected in the transcript between cues.
    func index(at time: Double) -> Int? { Self.index(at: time, in: lines) }

    /// Playback uses the original cue timing and clears the strip in gaps.
    func cue(at time: Double) -> String? {
        guard var index = Self.index(at: time, in: cues) else { return nil }
        while cueEnds[index] > time {
            let cue = cues[index]
            if time < cue.end { return cue.text }
            if index == 0 { break }
            index -= 1
        }
        return nil
    }

    /// Divides an SRT/VTT cue evenly between its words. SRT and VTT usually
    /// provide cue timing, not per-word timing, so this gives the subtitle
    /// strip stable Apple-Podcasts-style movement without changing cue timing.
    func word(at time: Double) -> WordHighlight? {
        guard var index = Self.index(at: time, in: cues) else { return nil }
        while cueEnds[index] > time {
            let cue = cues[index]
            guard time >= cue.start, time < cue.end else {
                if index == 0 { break }
                index -= 1
                continue
            }
            let words = cue.text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !words.isEmpty else { return nil }
            var ranges: [Range<String.Index>] = []
            var lower = cue.text.startIndex
            while lower < cue.text.endIndex {
                while lower < cue.text.endIndex, cue.text[lower].isWhitespace { lower = cue.text.index(after: lower) }
                guard lower < cue.text.endIndex else { break }
                var upper = lower
                while upper < cue.text.endIndex, !cue.text[upper].isWhitespace { upper = cue.text.index(after: upper) }
                ranges.append(lower..<upper)
                lower = upper
            }
            let exact = wordTimings[index]
            let wordIndex: Int
            if exact.count == ranges.count,
               let timed = exact.firstIndex(where: { time >= $0.start && time < $0.end }) {
                wordIndex = timed
            } else {
                let progress = max(0, min(1, (time - cue.start) / max(cue.end - cue.start, 0.001)))
                wordIndex = min(words.count - 1, Int(progress * Double(words.count)))
            }
            guard ranges.indices.contains(wordIndex) else { return nil }
            let range = ranges[wordIndex]
            let lowerOffset = cue.text.distance(from: cue.text.startIndex, to: range.lowerBound)
            let upperOffset = cue.text.distance(from: cue.text.startIndex, to: range.upperBound)
            let before = String(cue.text.prefix(lowerOffset))
            let foundWord = String(cue.text[range])
            let after = String(cue.text.suffix(cue.text.count - upperOffset))
            return WordHighlight(before: before, word: foundWord, after: after)
        }
        return nil
    }

    /// Join short cues into readable, searchable sentences for the transcript.
    private static func sentences(from cues: [Line]) -> [Line] {
        var lines: [Line] = []
        for piece in cues {
            guard var last = lines.last else {
                lines.append(piece)
                continue
            }
            // Some files say everything twice, line by line.
            if last.text.hasSuffix(piece.text), piece.start <= last.end + 0.1, piece.text.count > 12 { continue }
            let isWhole = last.text.last.map { ".?!…".contains($0) } ?? true
            if isWhole || last.text.count > 110 || piece.start - last.end > 2 || piece.start - last.start > 15 {
                lines.append(piece)
            } else {
                last.text += " " + piece.text
                last.end = max(piece.end, last.end)
                lines[lines.count - 1] = last
            }
        }
        return lines.enumerated().map { number, line in
            var line = line
            line.id = number
            return line
        }
    }

    private static func index(at time: Double, in lines: [Line]) -> Int? {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].start <= time { low = middle + 1 } else { high = middle }
        }
        return low == 0 ? nil : low - 1
    }

    /// What was said around that second, for a card.
    func words(around time: Double) -> String {
        lines.filter { $0.end > time - 12 && $0.start < time + 3 }.map(\.text).joined(separator: " ")
    }

    /// All words of `search`, in any order.
    func found(_ search: String) -> [Line] {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return lines }
        return lines.filter { line in words.allSatisfy { line.text.localizedStandardContains($0) } }
    }

    // MARK: Reading

    private static func pieces(of file: String) -> [TimedCue] {
        let rows = file.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var pieces: [TimedCue] = [], open: Line?, rawText = ""
        func close() {
            guard var line = open else { return }
            line.text = Self.plainText(rawText).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !line.text.isEmpty {
                pieces.append(TimedCue(line: line, words: Self.wordTimings(in: rawText, cue: line)))
            }
            open = nil
            rawText = ""
        }
        for row in rows {
            if let (start, end) = times(row) {
                close()
                open = Line(start: start, end: end, text: "")
            } else if row.allSatisfy(\.isWhitespace) {
                close()
            } else if open != nil {
                rawText += " " + row
            }
        }
        close()
        return pieces.sorted { $0.line.start < $1.line.start }
    }

    private static func plainText(_ text: String) -> String {
        text.replacing(/<[^>]*>|\{\\[^}]*\}/, with: "")
    }

    /// WebVTT permits inline timestamps to synchronize individual words.
    /// Other files keep the cue-level timing and use the even-word fallback.
    private static func wordTimings(in text: String, cue: Line) -> [WordTiming] {
        let markers = Array(text.matches(of: /<((?:\d{2}:)?\d{2}:\d{2}\.\d{3})>/))
        guard !markers.isEmpty else { return [] }

        var words: [WordTiming] = []
        for (index, marker) in markers.enumerated() {
            guard let start = seconds(Substring(marker.output.1)), start >= cue.start, start < cue.end else { return [] }
            let end: Double
            let textEnd: String.Index
            if markers.indices.contains(index + 1) {
                let next = markers[index + 1]
                guard let nextStart = seconds(Substring(next.output.1)), nextStart > start else { return [] }
                end = min(nextStart, cue.end)
                textEnd = next.range.lowerBound
            } else {
                end = cue.end
                textEnd = text.endIndex
            }
            guard end > start else { continue }
            let segment = plainText(String(text[marker.range.upperBound..<textEnd]))
            let segmentWords = segment.split(whereSeparator: \.isWhitespace)
            guard !segmentWords.isEmpty else { continue }
            let duration = (end - start) / Double(segmentWords.count)
            words += segmentWords.indices.map { offset in
                let wordStart = start + duration * Double(offset)
                return WordTiming(start: wordStart, end: offset == segmentWords.count - 1 ? end : wordStart + duration)
            }
        }
        return words.count == plainText(text).split(whereSeparator: \.isWhitespace).count ? words : []
    }

    private static func times(_ row: Substring) -> (Double, Double)? {
        guard let arrow = row.range(of: "-->"), let start = seconds(row[..<arrow.lowerBound]) else { return nil }
        // VTT puts the place on screen behind the time.
        let rest = row[arrow.upperBound...].split(whereSeparator: \.isWhitespace).first
        let end = rest == nil ? start + 3 : rest.flatMap { seconds($0) }
        guard let end, end.isFinite, end > start else { return nil }
        return (start, end)
    }

    /// "00:24:10,500", "24:10.500"
    private static func seconds(_ text: Substring) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        var sum = 0.0
        for part in parts {
            guard let value = Double(part), value.isFinite, value >= 0 else { return nil }
            sum = sum * 60 + value
        }
        return sum.isFinite ? sum : nil
    }
}
