//
//  NoteHistory.swift
//  BrowseFeature
//

import AnkiKit
import AppCore
import Dependencies
import Foundation

/// How a note was before a change.
struct NoteVersion: Codable, Hashable, Identifiable, Sendable {
    var date: Date
    var fields: [String]
    var id: Date { date }
}

/// Keeps the old versions of changed notes, one small file for each note. The
/// engine forgets them. They stay on this device.
struct NoteHistory: Sendable {
    static let limit = 30

    var folder: @Sendable () -> URL = {
        AccountStore.profileDirectory(for: ProfileScope.current()).appendingPathComponent("note-history", isDirectory: true)
    }

    /// The oldest version first.
    func versions(of note: NoteID) -> [NoteVersion] {
        guard let data = try? Data(contentsOf: file(note)) else { return [] }
        return (try? JSONDecoder().decode([NoteVersion].self, from: data)) ?? []
    }

    func add(_ fields: [String], of note: NoteID, date: Date = .now) throws {
        var versions = versions(of: note)
        guard versions.last?.fields != fields else { return }
        versions.append(NoteVersion(date: date, fields: fields))
        // The first version stays: it is how the card came.
        if versions.count > Self.limit { versions.remove(at: 1) }
        try FileManager.default.createDirectory(at: folder(), withIntermediateDirectories: true)
        try JSONEncoder().encode(versions).write(to: file(note), options: .atomic)
    }

    private func file(_ note: NoteID) -> URL {
        folder().appendingPathComponent("\(note.rawValue).json")
    }
}

extension NoteHistory: DependencyKey {
    static let liveValue = NoteHistory()
    static var testValue: NoteHistory {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return NoteHistory(folder: { folder })
    }
}

extension DependencyValues {
    var noteHistory: NoteHistory {
        get { self[NoteHistory.self] }
        set { self[NoteHistory.self] = newValue }
    }
}
