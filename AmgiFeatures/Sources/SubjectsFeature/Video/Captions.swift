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

    let lines: [Line]
    private let cues: [Line]
    private let cueEnds: [Double]

    var hasCues: Bool { !cues.isEmpty }

    init(_ data: Data) {
        let hasUTF16Marker = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        let utf16 = hasUTF16Marker ? String(data: data, encoding: .utf16) : nil
        self.init(utf16 ?? String(decoding: data, as: UTF8.self))
    }

    init(_ file: String = "") {
        let cues = Self.pieces(of: file)
        self.cues = cues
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

    private static func pieces(of file: String) -> [Line] {
        let rows = file.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var pieces: [Line] = [], open: Line?
        func close() {
            guard var line = open else { return }
            line.text = line.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !line.text.isEmpty { pieces.append(line) }
            open = nil
        }
        for row in rows {
            if let (start, end) = times(row) {
                close()
                open = Line(start: start, end: end, text: "")
            } else if row.allSatisfy(\.isWhitespace) {
                close()
            } else if open != nil {
                open?.text += " " + row.replacing(/<[^>]*>|\{\\[^}]*\}/, with: "")
            }
        }
        close()
        return pieces.sorted { $0.start < $1.start }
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
