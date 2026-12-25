//
//  VideoFolders.swift
//  SubjectsFeature
//

import Foundation

/// The folders with lecture videos that someone showed the app once. They can
/// lie in another app or on a disk, so the app keeps the right to read them.
/// One folder is enough for all subjects.
struct VideoFolders: Sendable {
    private static let key = "subjects.videoFolders"

    func add(_ url: URL) throws {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let new = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        // Choosing a folder again must not list it twice.
        let others = saved.filter { Self.folder($0)?.url.standardizedFileURL.path != url.standardizedFileURL.path }
        UserDefaults.standard.set(others + [new], forKey: Self.key)
    }

    /// Those that can be reached now. They have to be closed again.
    func open() -> OpenVideoFolders {
        var renewed: [Data] = [], open: [URL] = []
        for data in saved {
            guard let folder = Self.folder(data) else {
                // A disk that is not plugged in comes back.
                renewed.append(data)
                continue
            }
            let isOpen = folder.url.startAccessingSecurityScopedResource()
            let new = folder.isStale ? try? folder.url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil) : nil
            renewed.append(new ?? data)
            if isOpen { open.append(folder.url) }
        }
        if renewed != saved { UserDefaults.standard.set(renewed, forKey: Self.key) }
        return OpenVideoFolders(urls: open)
    }

    /// For a list of them.
    struct Folder: Identifiable, Equatable {
        /// `nil` while it can't be reached, such as on a disk that is not
        /// plugged in.
        let name: String?
        fileprivate let bookmark: Data

        var id: Data { bookmark }
    }

    var list: [Folder] { saved.map { Folder(name: Self.folder($0)?.url.lastPathComponent, bookmark: $0) } }

    /// The videos stay where they are.
    func forget(_ folder: Folder) {
        UserDefaults.standard.set(saved.filter { $0 != folder.bookmark }, forKey: Self.key)
    }

    private var saved: [Data] { UserDefaults.standard.array(forKey: Self.key) as? [Data] ?? [] }

    private static func folder(_ data: Data) -> (url: URL, isStale: Bool)? {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else { return nil }
        return (url, isStale)
    }
}

/// Open until nobody holds it any more.
final class OpenVideoFolders: Sendable {
    let urls: [URL]

    init(urls: [URL]) { self.urls = urls }

    deinit { urls.forEach { $0.stopAccessingSecurityScopedResource() } }
}
