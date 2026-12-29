//
//  Backups.swift
//  SubjectsFeature
//

import Foundation

/// What was written and all cards, as they were then. The PDFs and videos are
/// not in it: nobody changes them, and the originals are somewhere else.
struct Backup: Identifiable, Hashable, Sendable {
    let url: URL
    let date: Date

    var id: String { url.path }

    var folders: URL { url.appending(path: "Folders", directoryHint: .isDirectory) }
    var cardsFolder: URL { url.appending(path: "Cards", directoryHint: .isDirectory) }
    var answers: URL { url.appending(path: "Answers", directoryHint: .isDirectory) }
    /// The engine gives it a name of its own.
    var cards: URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: cardsFolder, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.pathExtension.lowercased() == "colpkg" }
    }
}

/// A folder with backups, one for each day. The cards come last into a backup,
/// so one without them was never finished.
struct Backups: Sendable {
    static let folderName = "Backups"
    /// In the folder that someone chose, next to other things.
    static let outsideName = "Amgi Backups"
    static let days = 7
    /// The pictures of the cards are large and never change, so all backups
    /// share them.
    private static let pictures = "Pictures"

    let root: URL
    /// For the names of the backups. They say the time of the place.
    var calendar = Calendar.current

    init(root: URL = .documentsDirectory.appending(path: Self.folderName, directoryHint: .isDirectory)) { self.root = root }

    var pictures: URL { root.appending(path: Self.pictures, directoryHint: .isDirectory) }

    // MARK: Names

    private var names: DateFormatter {
        let names = DateFormatter()
        // The same digits on every device.
        names.locale = Locale(identifier: "en_US_POSIX")
        names.timeZone = calendar.timeZone
        names.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return names
    }

    /// The newest first.
    func all() -> [Backup] {
        let names = names
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { url in names.date(from: url.lastPathComponent).map { Backup(url: url, date: $0) } }
            .filter { $0.cards != nil }
            .sorted { $0.date > $1.date }
    }

    /// Whether this day has no backup yet.
    func isDue(_ now: Date = .now) -> Bool { !all().contains { calendar.isDate($0.date, inSameDayAs: now) } }

    // MARK: Making one

    /// Where everything comes from.
    struct Source: Sendable {
        /// The folder with all folders.
        let subjects: URL
        /// The folder of the cards, with their pictures and the answers.
        let cards: URL
    }

    /// - Parameter keepCards: puts all cards as one file into a folder.
    @discardableResult
    func make(from source: Source, now: Date = .now, keepCards: (URL) throws -> Void) throws -> Backup {
        let backup = place(now), manager = FileManager.default
        do {
            try manager.createDirectory(at: backup.folders, withIntermediateDirectories: true)
            try copyWriting(from: source.subjects, to: backup.folders)
            try addMissing(from: source.cards.appending(path: "media"), to: pictures)
            try addMissing(from: source.cards.appending(path: "answers"), to: backup.answers)
            try manager.createDirectory(at: backup.cardsFolder, withIntermediateDirectories: true)
            try keepCards(backup.cardsFolder)
            guard backup.cards != nil else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            // Half a backup is worse than none: it looks like one.
            try? manager.removeItem(at: backup.url)
            throw error
        }
        return backup
    }

    /// The next second that is free: two in one second would be one folder.
    private func place(_ date: Date) -> Backup {
        let url = root.appending(path: names.string(from: date), directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? place(date.addingTimeInterval(1)) : Backup(url: url, date: date)
    }

    /// Everything that is not a slide or a video.
    private func copyWriting(from subjects: URL, to folder: URL) throws {
        for path in Self.paths(in: subjects) where Self.isKept(path) {
            try Self.copy(path.reduce(subjects) { $0.appending(path: $1) }, to: path.reduce(folder) { $0.appending(path: $1) })
        }
    }

    /// - Parameter path: below the folder of all folders.
    static func isKept(_ path: [String]) -> Bool {
        guard let name = path.last, path.first != SubjectFiles.trashFolder else { return false }
        if (name as NSString).pathExtension.lowercased() == "json" { return true }
        return path.dropFirst().first == SubjectFiles.writingFolder || StorageUse.kind(of: path) == .writing
    }

    /// Those that are there already stay as they are.
    private func addMissing(from source: URL, to target: URL) throws {
        let there = Set(Self.paths(in: target))
        for path in Self.paths(in: source) where !there.contains(path) {
            try Self.copy(path.reduce(source) { $0.appending(path: $1) }, to: path.reduce(target) { $0.appending(path: $1) })
        }
    }

    private static func paths(in folder: URL) -> [[String]] {
        var paths: [[String]] = []
        StorageUse.each(in: folder) { path, _ in paths.append(path) }
        return paths
    }

    /// On the same disk this takes no space until one of the two changes.
    private static func copy(_ file: URL, to target: URL) throws {
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try FileManager.default.copyItem(at: file, to: target)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            // Someone deleted it just now.
        }
    }

    // MARK: Another place

    /// A backup that is whole, once more in this folder.
    func take(_ backup: Backup, from other: Backups) throws {
        let new = Backup(url: root.appending(path: backup.url.lastPathComponent, directoryHint: .isDirectory), date: backup.date)
        guard new.cards == nil else { return }
        try FileManager.default.createDirectory(at: new.url, withIntermediateDirectories: true)
        try addMissing(from: other.pictures, to: pictures)
        try addMissing(from: backup.folders, to: new.folders)
        try addMissing(from: backup.answers, to: new.answers)
        try addMissing(from: backup.cardsFolder, to: new.cardsFolder)
    }

    // MARK: Old ones

    /// Of a day that is over, the last one stays. Older days go.
    /// - Parameters:
    ///   - kept: one that is needed right now.
    ///   - names: only among these. `nil` for all.
    func thin(days: Int = Self.days, except kept: Backup? = nil, among names: Set<String>? = nil, now: Date = .now) {
        let mine = all().filter { names?.contains($0.url.lastPathComponent) ?? true }
        for backup in Self.old(mine, days: days, now: now, calendar) where backup != kept { try? delete(backup) }
    }

    static func old(_ all: [Backup], days: Int, now: Date, _ calendar: Calendar) -> [Backup] {
        var seen: [Date] = [], old: [Backup] = []
        for backup in all.sorted(by: { $0.date > $1.date }) {
            let day = calendar.startOfDay(for: backup.date), isToday = calendar.isDate(day, inSameDayAs: now)
            if !seen.contains(day) { seen.append(day) } else if !isToday { old.append(backup); continue }
            if seen.count > days { old.append(backup) }
        }
        return old
    }

    func delete(_ backup: Backup) throws { try FileManager.default.removeItem(at: backup.url) }

    // MARK: Going back

    /// Everything that was written then, as it was. What came later in other
    /// files stays.
    static func putBackWriting(of backup: Backup, to subjects: URL) throws {
        for path in paths(in: backup.folders) {
            let old = path.reduce(backup.folders) { $0.appending(path: $1) }, file = path.reduce(subjects) { $0.appending(path: $1) }
            let data = try Data(contentsOf: old)
            if (try? Data(contentsOf: file)) == data { continue }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        }
    }

    /// The pictures of the cards that are not there any more, and the answers
    /// to them.
    func putBackPictures(of backup: Backup, to cards: URL) throws {
        try addMissing(from: pictures, to: cards.appending(path: "media"))
        try addMissing(from: backup.answers, to: cards.appending(path: "answers"))
    }
}
