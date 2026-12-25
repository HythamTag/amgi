//
//  SearchIndex.swift
//  SubjectsFeature
//

import Foundation
import Handwriting
import PDFKit
import PencilKit

/// The words of all documents and of everything written by hand. Reading them
/// takes a while the first time, so they are kept, and read again only when a
/// file has changed. The iPad may delete them when it needs the space.
actor SearchIndex {
    static let shared = SearchIndex(folder: .cachesDirectory.appending(path: "Words", directoryHint: .isDirectory))

    private struct Stamp: Codable, Equatable {
        var size: Int
        var changed: Date

        init?(_ file: URL) {
            // A URL remembers what it was asked before.
            var file = file
            file.removeAllCachedResourceValues()
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let changed = values.contentModificationDate else { return nil }
            self.size = size
            self.changed = changed
        }
    }

    private struct Printed: Codable {
        var path: String
        var stamp: Stamp
        var pages: [String]
    }

    private struct Written: Codable {
        struct File: Codable {
            var stamp: Stamp
            var lines: [InkWords.Line]
        }

        var path: String
        var languages: String
        var files: [String: File] = [:]
    }

    private let folder: URL
    private var printed: [String: (stamp: Stamp, pages: [SearchText])] = [:]
    private var written: [String: Written] = [:]

    init(folder: URL) { self.folder = folder }

    // MARK: Printed words

    /// The words of each page of a PDF.
    /// - Parameter name: the same for the same file also after an update of
    ///   the app, which moves all folders.
    func pages(of document: URL, name: String) async -> [SearchText] {
        guard let stamp = Stamp(document) else { return [] }
        if let known = printed[name], known.stamp == stamp { return known.pages }
        if let kept: Printed = load(name), kept.path == name, kept.stamp == stamp {
            let pages = await Self.texts(kept.pages)
            printed[name] = (stamp, pages)
            return pages
        }
        guard let read = await Self.read(document) else { return [] }
        printed[name] = (stamp, read.pages)
        // What is behind a password stays out of other files.
        if !read.isSecret { save(Printed(path: name, stamp: stamp, pages: read.pages.map(\.shown)), name) }
        return read.pages
    }

    @concurrent
    private static func texts(_ pages: [String]) async -> [SearchText] { pages.map(SearchText.init) }

    @concurrent
    private static func read(_ document: URL) async -> (pages: [SearchText], isSecret: Bool)? {
        guard let pdf = PDFDocument.readable(document) else { return nil }
        var pages: [SearchText] = []
        for number in 0..<pdf.pageCount {
            guard !Task.isCancelled else { return nil }
            pages.append(autoreleasepool { SearchText(pdf.page(at: number)?.string ?? "") })
        }
        return (pages, pdf.isEncrypted)
    }

    // MARK: Handwriting

    /// The lines of each file with ink in a folder.
    func lines(in writing: URL, name: String) async -> [String: [InkWords.Line]] {
        let inside = (try? FileManager.default.contentsOfDirectory(at: writing, includingPropertiesForKeys: nil)) ?? []
        let ink = inside.filter { $0.pathExtension == "ink" }
        let name = "writing of " + name, languages = ReaderSettings.current.languages
        var known: Written = written[name] ?? load(name) ?? Written(path: name, languages: languages.rawValue)
        if known.path != name || known.languages != languages.rawValue { known = Written(path: name, languages: languages.rawValue) }
        var new = known, isChanged = false
        new.files = known.files.filter { file in ink.contains { $0.lastPathComponent == file.key } }
        if new.files.count != known.files.count { isChanged = true }
        for file in ink {
            guard let stamp = Stamp(file), new.files[file.lastPathComponent]?.stamp != stamp else { continue }
            guard let lines = await Self.lines(in: file, languages.codes) else { continue }
            new.files[file.lastPathComponent] = .init(stamp: stamp, lines: lines)
            isChanged = true
        }
        if isChanged { save(new, name) }
        written[name] = new
        return new.files.mapValues(\.lines)
    }

    /// `nil` when it could not be read now.
    @concurrent
    private static func lines(in file: URL, _ languages: [String]) async -> [InkWords.Line]? {
        guard !Task.isCancelled, let data = try? Data(contentsOf: file), let drawing = try? PKDrawing(data: data) else { return nil }
        return try? await InkWords.read(InkStroke.strokes(of: drawing.strokes), languages: languages)
    }

    // MARK: Files

    private func file(_ name: String) -> URL {
        // The same on every start, unlike `hashValue`.
        let hash = name.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return folder.appending(path: String(hash, radix: 16) + ".json")
    }

    private func load<Kept: Decodable>(_ name: String) -> Kept? {
        (try? Data(contentsOf: file(name))).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
    }

    /// Without it the words are only read once more.
    private func save(_ kept: some Encodable, _ name: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: file(name), options: .atomic)
    }
}
