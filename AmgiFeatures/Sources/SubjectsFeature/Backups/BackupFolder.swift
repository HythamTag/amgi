//
//  BackupFolder.swift
//  SubjectsFeature
//

import Foundation

/// The folder outside the app for the newest backups. It stays when the app is
/// deleted.
struct BackupFolder: Sendable {
    private static let key = "backups.folder"
    /// The names of those that this app put there. Others may be all that is
    /// left of an app that was deleted, so they stay.
    private static let own = "backups.folder.own"
    static let days = 2

    var isChosen: Bool { UserDefaults.standard.data(forKey: Self.key) != nil }

    /// `nil` while it can't be reached.
    var name: String? { resolved()?.lastPathComponent }

    func choose(_ url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let new = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(new, forKey: Self.key)
    }

    /// The backups in it stay.
    func forget() { UserDefaults.standard.removeObject(forKey: Self.key) }

    var ownNames: Set<String> { Set(UserDefaults.standard.stringArray(forKey: Self.own) ?? []) }

    func add(_ backup: Backup) {
        // Only the last ones can still be there.
        let names = ownNames.union([backup.url.lastPathComponent]).sorted().suffix(30)
        UserDefaults.standard.set(Array(names), forKey: Self.own)
    }

    private func resolved() -> URL? {
        var isStale = false
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else { return nil }
        if isStale { try? choose(url) }
        return url
    }

    /// The folder is open only as long as this runs.
    func use<Result>(_ work: (Backups) throws -> Result) throws -> Result {
        guard let url = resolved() else { throw CocoaError(.fileNoSuchFile) }
        return try Self.use(url, work)
    }

    /// - Parameter url: a folder that has backups in it, or is one of ours.
    static func use<Result>(_ url: URL, _ work: (Backups) throws -> Result) throws -> Result {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let isOurs = [Backups.outsideName, Backups.folderName].contains(url.lastPathComponent)
        return try work(Backups(root: isOurs ? url : url.appending(path: Backups.outsideName, directoryHint: .isDirectory)))
    }
}
