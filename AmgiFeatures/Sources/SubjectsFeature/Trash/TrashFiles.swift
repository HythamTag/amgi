//
//  TrashFiles.swift
//  SubjectsFeature
//

import Foundation

/// A file or a folder that someone deleted. It can come back for a while.
struct TrashItem: Codable, Identifiable, Equatable, Sendable {
    /// After that it is gone for good.
    static let days = 30

    let id: UUID
    /// Without its ending.
    var name: String
    var isFolder: Bool
    /// The folder that a file was in.
    var from: Subject.ID
    var date: Date
    /// What was planned with it.
    var tasks: [PlanTask] = []

    init(name: String, isFolder: Bool, from: Subject.ID, date: Date, tasks: [PlanTask]) {
        id = UUID()
        self.name = name
        self.isFolder = isFolder
        self.from = from
        self.date = date
        self.tasks = tasks
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        isFolder = try values.decode(Bool.self, forKey: .isFolder)
        from = try values.decode(String.self, forKey: .from)
        date = try values.decode(Date.self, forKey: .date)
        tasks = (try? values.decode(Readable<PlanTask>.self, forKey: .tasks).elements) ?? []
    }

    func daysLeft(_ now: Date = .now) -> Int {
        max(0, Self.days - Int(now.timeIntervalSince(date) / 86_400))
    }
}

/// Each item lies in a folder of its own, beside a file that says what it is.
/// For a file that folder looks like the one it came from, so its writing
/// keeps its place too.
extension SubjectFiles {
    private static let trashFile = "trash.json"

    /// Hidden: the Files app would show it as one more folder.
    static let trashFolder = ".Trash"
    private var trash: URL { root.appending(path: Self.trashFolder, directoryHint: .isDirectory) }

    private func place(of item: TrashItem) -> Subject {
        Subject(url: trash.appending(path: item.id.uuidString, directoryHint: .isDirectory))
    }

    /// The newest first. What can't be read stays where it is.
    func trashItems() -> [TrashItem] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: Self.trashFile)),
                  let item = try? JSONDecoder().decode(TrashItem.self, from: data),
                  item.id.uuidString == folder.lastPathComponent else { return nil }
            return item
        }
        .sorted { $0.date > $1.date }
    }

    func trash(_ file: SubjectFile, of subject: Subject, tasks: [PlanTask] = [], now: Date = .now) throws -> TrashItem {
        let item = TrashItem(name: file.name, isFolder: false, from: subject.id, date: now, tasks: tasks)
        try put(item) { _ = try move(file, from: subject, to: $0, keepsPlace: true) }
        return item
    }

    func trash(_ subject: Subject, tasks: [PlanTask] = [], now: Date = .now) throws -> TrashItem {
        let item = TrashItem(name: subject.name, isFolder: true, from: subject.id, date: now, tasks: tasks)
        try put(item) { place in
            try FileManager.default.moveItem(at: subject.url, to: place.url.appending(path: subject.name, directoryHint: .isDirectory))
        }
        return item
    }

    /// Says first what comes, so that nothing is ever there without a name.
    private func put(_ item: TrashItem, _ move: (Subject) throws -> Void) throws {
        let place = place(of: item)
        try FileManager.default.createDirectory(at: place.url, withIntermediateDirectories: true)
        do {
            try JSONEncoder().encode(item).write(to: place.url.appending(path: Self.trashFile), options: .atomic)
            try move(place)
        } catch {
            // `move` leaves everything where it was when it fails.
            try? FileManager.default.removeItem(at: place.url)
            throw error
        }
    }

    enum PutBack: Equatable {
        case folder(Subject)
        case file(SubjectFile, Subject)
    }

    /// Where it was, or among the files without a folder when that one is
    /// gone. Another name when its own is taken.
    func putBack(_ item: TrashItem) throws -> PutBack {
        let place = place(of: item)
        let result: PutBack
        if item.isFolder {
            let name = try freeFolderName(item.name)
            let target = Subject(url: root.appending(path: name, directoryHint: .isDirectory))
            try FileManager.default.moveItem(at: place.url.appending(path: item.name, directoryHint: .isDirectory), to: target.url)
            result = .folder(target)
        } else {
            let contents = contents(of: place)
            guard let file = contents.all.first else { throw SubjectFileError.gone(item.name) }
            let target = try item.from == unsorted.id ? unsorted : subjects().first { $0.id == item.from } ?? unsorted
            result = .file(try move(file, from: place, to: target, keepsPlace: true), target)
        }
        try FileManager.default.removeItem(at: place.url)
        return result
    }

    private func freeFolderName(_ name: String) throws -> String {
        let taken = Set(try subjects().map { $0.name.lowercased() })
        return ([name] + (2...taken.count + 2).map { "\(name) \($0)" }).first { !taken.contains($0.lowercased()) } ?? name
    }

    func deleteForGood(_ item: TrashItem) throws {
        try FileManager.default.removeItem(at: place(of: item).url)
    }

    /// - Returns: what is left.
    func dropOldTrash(now: Date = .now) -> [TrashItem] {
        trashItems().filter { item in
            guard item.daysLeft(now) == 0 else { return true }
            try? deleteForGood(item)
            return false
        }
    }
}
