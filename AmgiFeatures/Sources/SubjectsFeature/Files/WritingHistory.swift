//
//  WritingHistory.swift
//  SubjectsFeature
//

import Foundation

/// How a document was written on before, for a month. A version holds only the
/// files that were changed after it, as they were then. All others are the
/// same as in the next version, or as now.
struct WritingHistory: Sendable {
    struct Version: Identifiable, Hashable, Sendable {
        let url: URL
        /// From then on it was changed.
        let date: Date

        var id: String { url.lastPathComponent }
    }

    static let folderName = "Older"
    static let days = 30
    /// What someone writes within ten minutes is one version.
    static let span: TimeInterval = 600
    private static let index = "index.json"
    private static let mark = "went-back"

    /// The folder with the ink.
    let writing: URL

    private var folder: URL { writing.appending(path: Self.folderName, directoryHint: .isDirectory) }

    /// The oldest first.
    func versions() -> [Version] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap { name in
            Int(name).map { stamp in
                let url = folder.appending(path: name, directoryHint: .isDirectory)
                return Version(url: url, date: Date(timeIntervalSince1970: Double(stamp) / 1000))
            }
        }
        .sorted { $0.date < $1.date }
    }

    // MARK: Keeping

    /// Before a file gets something else in it, or goes away. The first one of
    /// a version counts.
    func keep(_ name: String, now: Date = .now) {
        try? keep(name, in: current(now))
    }

    /// Whether this version has the file already.
    func holds(_ name: String, now: Date = .now) -> Bool {
        guard let last = versions().last, isOpen(last, now) else { return false }
        return FileManager.default.fileExists(atPath: last.url.appending(path: name).path)
    }

    private func isOpen(_ version: Version, _ now: Date) -> Bool { now.timeIntervalSince(version.date) < Self.span }

    private func current(_ now: Date) -> Version {
        guard let last = versions().last, isOpen(last, now) else { return new(now) }
        return last
    }

    private func new(_ now: Date) -> Version {
        var stamp = Int(now.timeIntervalSince1970 * 1000)
        // Later than all others, even when someone set the clock back.
        if let last = versions().last.flatMap({ Int($0.id) }) { stamp = max(stamp, last + 1) }
        let url = folder.appending(path: String(stamp), directoryHint: .isDirectory)
        return Version(url: url, date: Date(timeIntervalSince1970: Double(stamp) / 1000))
    }

    /// An empty file stands for one that was not there.
    private func keep(_ name: String, in version: Version) throws {
        let manager = FileManager.default, file = writing.appending(path: name), kept = version.url.appending(path: name)
        guard !manager.fileExists(atPath: kept.path) else { return }
        try manager.createDirectory(at: version.url, withIntermediateDirectories: true)
        if manager.fileExists(atPath: file.path) {
            try manager.copyItem(at: file, to: kept)
        } else {
            try Data().write(to: kept)
        }
    }

    // MARK: Looking back

    private static func names(in place: URL) -> [String] {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? []
        return all.filter { $0 == index || $0.hasSuffix(".ink") }
    }

    /// Where every file of the writing is as it was then. `nil` is now.
    func files(of version: Version?) -> [String: URL] {
        var found: [String: URL] = [:], seen: Set<String> = []
        let later = version.map { first in versions().filter { $0.date >= first.date } } ?? []
        for place in later.map(\.url) + [writing] {
            for name in Self.names(in: place) where seen.insert(name).inserted {
                let file = place.appending(path: name)
                if !isEmpty(file) { found[name] = file }
            }
        }
        return found
    }

    private func isEmpty(_ file: URL) -> Bool {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
        return (size ?? 0) == 0
    }

    /// The files that were changed between this version and the next one.
    func changed(after version: Version) -> [String] { Self.names(in: version.url).sorted() }

    /// Someone went back to an older version then.
    func wentBack(after version: Version) -> Bool {
        FileManager.default.fileExists(atPath: version.url.appending(path: Self.mark).path)
    }

    // MARK: Going back

    /// Writes everything as it was then.
    /// - Returns: how it was just before that. So this can be undone too.
    @discardableResult
    func goBack(to version: Version, now: Date = .now) throws -> Version {
        let manager = FileManager.default
        let then = files(of: version), before = new(now)
        try manager.createDirectory(at: before.url, withIntermediateDirectories: true)
        try Data().write(to: before.url.appending(path: Self.mark))
        // The list of the pages comes last: until then it is as it was.
        for name in Set(then.keys).union(Self.names(in: writing)).subtracting([Self.index]).sorted() {
            let file = writing.appending(path: name), old = then[name]
            guard old?.path != file.path else { continue }
            try keep(name, in: before)
            if let old {
                try Data(contentsOf: old).write(to: file, options: .atomic)
            } else if manager.fileExists(atPath: file.path) {
                try manager.removeItem(at: file)
            }
        }
        let file = writing.appending(path: Self.index)
        guard then[Self.index]?.path != file.path, then[Self.index] != nil || manager.fileExists(atPath: file.path) else { return before }
        try keep(Self.index, in: before)
        var index = try then[Self.index].map(read) ?? WritingIndex()
        // Links lead to the document, whatever is written on it.
        if manager.fileExists(atPath: file.path) { index.id = try read(file).id ?? index.id }
        try JSONEncoder().encode(index).write(to: file, options: .atomic)
        return before
    }

    private func read(_ file: URL) throws -> WritingIndex {
        try JSONDecoder().decode(WritingIndex.self, from: Data(contentsOf: file))
    }

    // MARK: Letting go

    /// All versions of the last two days, then the first one of each day, and
    /// nothing that is older than a month.
    func thin(now: Date = .now, calendar: Calendar = .current) {
        var kept: Version?
        for version in versions() {
            let age = now.timeIntervalSince(version.date)
            if age > Double(Self.days) * 86_400 {
                try? FileManager.default.removeItem(at: version.url)
            } else if age > 2 * 86_400, let first = kept, calendar.isDate(first.date, inSameDayAs: version.date) {
                try? merge(version, into: first)
            } else {
                kept = version
            }
        }
    }

    private func merge(_ version: Version, into first: Version) throws {
        for name in Self.names(in: version.url) {
            let target = first.url.appending(path: name)
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            try FileManager.default.moveItem(at: version.url.appending(path: name), to: target)
        }
        try FileManager.default.removeItem(at: version.url)
    }

    /// The pictures, formulas and printed pages that an older version shows.
    var usedFiles: Set<String> {
        versions().reduce(into: []) { used, version in
            let file = version.url.appending(path: Self.index)
            if !isEmpty(file), let index = try? read(file) { used.formUnion(index.usedFiles) }
        }
    }

    /// These pages were deleted for good, so no older version has them either.
    func forget(_ pages: Set<UUID>, derivations: Set<UUID>) {
        let ink = pages.map(InkKey.sheet) + derivations.map(InkKey.derivation)
        for version in versions() {
            for key in ink { try? FileManager.default.removeItem(at: version.url.appending(path: key.fileName)) }
            let file = version.url.appending(path: Self.index)
            guard !isEmpty(file), var index = try? read(file) else { continue }
            let before = index
            index.delete(Set((index.notebook?.pages ?? []).indices.filter { pages.contains(index.notebook?.pages[$0].id ?? UUID()) }))
            index.notebook?.deleted.removeAll { pages.contains($0.id) }
            if index != before { try? JSONEncoder().encode(index).write(to: file, options: .atomic) }
        }
    }
}

extension WritingIndex {
    /// Without what only says where someone was reading, and with what beside
    /// it. For this alone there is no older version.
    var written: WritingIndex {
        var new = self
        new.lastPage = 0
        new.boardView = nil
        new.id = nil
        new.second = nil
        return new
    }
}
