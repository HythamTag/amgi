//
//  LearnedStore.swift
//  Handwriting
//

package import CoreGraphics
package import Foundation
import Synchronization

/// Keeps what the app learned about someone's hand on this device: the
/// corrections, and lines of writing together with their right text. A computer
/// can train a reader with those.
package final class LearnedStore: Sendable {
    package static let shared = LearnedStore(folder: .applicationSupportDirectory.appending(path: "Handwriting"))

    /// A line of writing and what it says.
    package struct Example: Codable, Sendable {
        package var tex: String
        /// x and y one after the other, for each stroke.
        package var strokes: [[Double]]

        package init(tex: String, strokes: [InkStroke]) {
            self.tex = tex
            self.strokes = strokes.map { $0.points.flatMap { [Self.short($0.x), Self.short($0.y)] } }
        }

        private static func short(_ number: CGFloat) -> Double { (Double(number) * 10).rounded() / 10 }
    }

    /// So many of them are enough to train with.
    package static let enough = 200

    private let folder: URL
    private let known: Mutex<LearnedSigns>

    private var signsFile: URL { folder.appending(path: "signs.json") }
    package var examplesFile: URL { folder.appending(path: "examples.jsonl") }

    package init(folder: URL) {
        self.folder = folder
        let saved = (try? Data(contentsOf: folder.appending(path: "signs.json"))).flatMap { try? JSONDecoder().decode(LearnedSigns.self, from: $0) }
        known = Mutex(saved ?? LearnedSigns())
    }

    package var signs: LearnedSigns { known.withLock { $0 } }

    package var exampleCount: Int {
        guard let data = try? Data(contentsOf: examplesFile) else { return 0 }
        return data.count { $0 == UInt8(ascii: "\n") }
    }

    /// Formulas that someone corrected once can come again.
    package var formulas: [String] {
        guard let data = try? Data(contentsOf: examplesFile) else { return [] }
        return data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(Example.self, from: $0).tex }
    }

    /// Someone copied a formula, so it is known what the writing says.
    package func teach(_ line: ReadLine, tex: String) throws {
        try learn(from: line.corrected(tex), keepsAll: true)
    }

    /// After someone took over a line, corrected or not.
    package func learn(from line: ReadLine, keepsAll: Bool = false) throws {
        guard line.kind == .formula, !line.signs.isEmpty else { return }
        let changes = Self.changes(from: line.read.map(\.text), to: line.signs.map(\.text))
        let new = known.withLock { known in
            for change in changes.fixes { known.note(read: change.read, meant: change.meant) }
            known.noteKept(changes.kept)
            return known
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(new).write(to: signsFile, options: .atomic)
        // What was right at once teaches nothing new.
        if keepsAll || line.read.map(\.text) != line.signs.map(\.text) { try add(Example(tex: line.signs.tex, strokes: line.strokes)) }
    }

    package func add(_ example: Example) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let line = try JSONEncoder().encode(example) + Data("\n".utf8)
        if let file = try? FileHandle(forWritingTo: examplesFile) {
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: line)
        } else {
            try line.write(to: examplesFile, options: .atomic)
        }
    }

    package func forgetAll() throws {
        known.withLock { $0 = LearnedSigns() }
        for file in [signsFile, examplesFile] where FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    }

    /// Signs that were replaced one by one, and those that stayed. When the two
    /// lines have little in common, someone wrote something else.
    static func changes(from read: [String], to meant: [String]) -> (fixes: [(read: String, meant: String)], kept: [String]) {
        let pairs = SignPairs(from: read, to: meant)
        guard pairs.changeCount <= max(read.count, 4) else { return ([], []) }
        let fixes = pairs.replaced.map { (read: read[$0.old], meant: meant[$0.new]) }
        return (fixes.filter { TeXSigns.isVisible($0.read) && TeXSigns.isVisible($0.meant) }, pairs.same.map { read[$0] })
    }
}
