//
//  StorageUse.swift
//  SubjectsFeature
//

import Foundation
import Theme

/// How much space the app takes, and with what.
struct StorageUse: Equatable, Sendable {
    enum Kind: CaseIterable, Identifiable, Sendable {
        case videos, slides, writing, cards, oldVersions, trash, backups

        var id: Self { self }

        var label: String {
            switch self {
            case .videos: L("Lecture Videos")
            case .slides: L("Slides and Other Files")
            case .writing: L("My Writing")
            case .cards: L("Cards and Their Pictures")
            case .oldVersions: L("Old Versions of Slides")
            case .trash: L("Trash")
            case .backups: L("Backups")
            }
        }
    }

    private(set) var bytes: [Kind: Int64] = [:]
    /// Of the iPad.
    var free: Int64?

    var total: Int64 { bytes.values.reduce(0, +) }

    /// Below this, videos and copies of the cards may not fit any more.
    static let tight: Int64 = 1_000_000_000

    var isTight: Bool { free.map { $0 < Self.tight } ?? false }

    /// - Parameters:
    ///   - subjects: the folder with all folders.
    ///   - cards: the collections, with their pictures.
    ///   - documents: what the Files app shows; the backups are in there.
    @concurrent
    static func measured(subjects: URL, cards: URL, documents: URL) async -> StorageUse {
        var use = StorageUse()
        each(in: subjects) { path, size in use.bytes[kind(of: path), default: 0] += size }
        each(in: cards) { _, size in use.bytes[.cards, default: 0] += size }
        let folders = (try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where folder.lastPathComponent.hasPrefix("Backups") {
            each(in: folder) { _, size in use.bytes[.backups, default: 0] += size }
        }
        use.free = freeSpace()
        return use
    }

    static func text(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }

    static func freeSpace() -> Int64? {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// - Parameter path: below the folder of all folders, such as
    ///   `RL/Lectures/01.pdf`.
    static func kind(of path: [String]) -> Kind {
        if path.first == SubjectFiles.trashFolder { return .trash }
        let inside = path.dropFirst()
        let isWriting = inside.first == SubjectFiles.writingFolder
        if (isWriting ? inside.dropFirst() : inside).first == SubjectFiles.oldVersionsFolder { return .oldVersions }
        let isNotebook = inside.contains { SubjectFiles.notebookExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
        if isWriting || isNotebook { return .writing }
        return LectureVideo.isVideo(path.last ?? "") ? .videos : .slides
    }

    /// Also what is hidden: the trash is.
    static func each(in folder: URL, _ use: (_ path: [String], _ size: Int64) -> Void) {
        let base = folder.standardizedFileURL.pathComponents.count
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]) else { return }
        while let url = walker.nextObject() as? URL {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true else { continue }
            use(Array(url.standardizedFileURL.pathComponents.dropFirst(base)), Int64(values.fileSize ?? 0))
        }
    }
}

extension LectureVideo {
    static func isVideo(_ name: String) -> Bool { LectureVideos.types.contains((name as NSString).pathExtension.lowercased()) }
}

/// A file that takes a lot of space.
struct LargeFile: Identifiable, Equatable, Sendable {
    let url: URL
    let folder: String
    let size: Int64

    var id: String { url.path }
    var name: String { url.deletingPathExtension().lastPathComponent }

    /// The videos in the folders, the largest first.
    @concurrent
    static func videos(in subjects: URL) async -> [LargeFile] {
        var found: [LargeFile] = []
        StorageUse.each(in: subjects) { path, size in
            guard StorageUse.kind(of: path) == .videos, let folder = path.first else { return }
            found.append(LargeFile(url: path.reduce(subjects) { $0.appending(path: $1) }, folder: folder, size: size))
        }
        return found.sorted { ($0.size, $1.id) > ($1.size, $0.id) }
    }
}
