//
//  SubjectFiles.swift
//  SubjectsFeature
//

import Foundation
import PDFKit
import Theme

/// One subject: a folder that holds its PDFs and handwritten notes.
package struct Subject: Identifiable, Hashable, Sendable {
    let url: URL

    package var id: String { url.lastPathComponent }
    package var name: String { url.lastPathComponent }
}

/// A PDF or a handwritten note inside a subject.
struct SubjectFile: Identifiable, Hashable, Sendable {
    let url: URL
    /// The folder inside the subject; empty at its top level.
    let folder: String

    var id: String { folder + "/" + url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var isNote: Bool { url.pathExtension.lowercased() == SubjectFiles.noteExtension }
}

struct SubjectContents: Equatable, Sendable {
    var documents: [SubjectFile] = []
    var notes: [SubjectFile] = []

    /// The folders that hold documents, the top level first.
    var folders: [String] {
        Set(documents.map(\.folder)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// What belongs to a subject besides its files. All optional: files of older
/// versions lack the newer ones.
struct SubjectSettings: Codable, Equatable, Sendable {
    var deckID: Int64?
    var deckName: String?
    var colorName: String?
    var examDate: Date?

    /// A colour of a newer version that this one does not know is blue.
    var tint: FolderTint { colorName.flatMap(FolderTint.init(rawValue:)) ?? .blue }
}

enum SubjectFileError: LocalizedError {
    case emptyName
    case nameTaken(String)
    case unreadable(String)
    case locked(String)
    case noDocuments(String)
    case notAdded([String])

    var errorDescription: String? {
        switch self {
        case .emptyName: L("Enter a name.")
        case .nameTaken(let name): L("“\(name)” already exists.")
        case .unreadable(let name): L("“\(name)” can't be read as a PDF.")
        case .locked(let name): L("“\(name)” is protected with a password.")
        case .noDocuments(let name): L("There are no PDFs in “\(name)”.")
        case .notAdded(let names): L("These files couldn't be added: \(names.formatted())")
        }
    }
}

/// Everything on disk. The folder is part of the app's documents, so it shows
/// up in the Files app and people can put PDFs in it themselves.
struct SubjectFiles: Sendable {
    static let writingFolder = "Amgi Writing"
    static let notesFolder = "Notes"
    static let noteExtension = "amginote"
    private static let settingsFile = "subject.json"

    let root: URL

    init(root: URL = .documentsDirectory.appending(path: "Subjects", directoryHint: .isDirectory)) {
        self.root = root
    }

    // MARK: Subjects

    func subjects() throws -> [Subject] {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return try FileManager.default
            .contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
            .filter(isFolder)
            .map { Subject(url: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func create(_ name: String) throws -> Subject {
        let url = try newFolder(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return Subject(url: url)
    }

    func rename(_ subject: Subject, to name: String) throws -> Subject {
        guard Self.cleaned(name) != subject.name else { return subject }
        let url = try newFolder(name)
        try FileManager.default.moveItem(at: subject.url, to: url)
        return Subject(url: url)
    }

    func delete(_ subject: Subject) throws {
        try FileManager.default.removeItem(at: subject.url)
    }

    func settings(of subject: Subject) -> SubjectSettings {
        guard let data = try? Data(contentsOf: subject.url.appending(path: Self.settingsFile)) else { return .init() }
        return (try? JSONDecoder().decode(SubjectSettings.self, from: data)) ?? .init()
    }

    func save(_ settings: SubjectSettings, of subject: Subject) throws {
        let data = try JSONEncoder().encode(settings)
        try data.write(to: subject.url.appending(path: Self.settingsFile), options: .atomic)
    }

    // MARK: Files

    func contents(of subject: Subject) -> SubjectContents {
        var contents = SubjectContents()
        for file in files(in: subject.url) {
            switch file.url.pathExtension.lowercased() {
            case "pdf": contents.documents.append(file)
            case Self.noteExtension: contents.notes.append(file)
            default: break
            }
        }
        return contents
    }

    /// Copies a PDF, or all PDFs of a folder with the folders they are in.
    /// The original stays where it is. What is there already is not added
    /// again, so a folder can be chosen once more when it has new files.
    func add(_ source: URL, to subject: Subject) throws {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }

        guard isFolder(source) else {
            try copyDocument(source, to: subject.url)
            return
        }
        let documents = files(in: source).filter { $0.url.pathExtension.lowercased() == "pdf" }
        guard !documents.isEmpty else { throw SubjectFileError.noDocuments(source.lastPathComponent) }
        // The chosen folder is usually the subject itself.
        let isSubject = source.lastPathComponent.localizedCaseInsensitiveCompare(subject.name) == .orderedSame
        let base = isSubject ? subject.url : subject.url.appending(path: source.lastPathComponent, directoryHint: .isDirectory)
        // One bad file must not keep the others out.
        var failed: [String] = []
        for document in documents {
            let target = document.folder.isEmpty ? base : base.appending(path: document.folder, directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                try copyDocument(document.url, to: target)
            } catch {
                failed.append(document.name)
            }
        }
        if !failed.isEmpty { throw SubjectFileError.notAdded(failed) }
    }

    /// Deletes a file and what was written on it.
    func delete(_ file: SubjectFile, of subject: Subject) throws {
        try FileManager.default.removeItem(at: file.url)
        let writing = writing(on: file, of: subject).url
        if FileManager.default.fileExists(atPath: writing.path) {
            try FileManager.default.removeItem(at: writing)
        }
    }

    func writing(on file: SubjectFile, of subject: Subject) -> WritingFolder {
        var url = subject.url.appending(path: Self.writingFolder, directoryHint: .isDirectory)
        if !file.folder.isEmpty { url.append(path: file.folder, directoryHint: .isDirectory) }
        return WritingFolder(url: url.appending(path: file.url.lastPathComponent, directoryHint: .isDirectory))
    }

    // MARK: Notes

    func createNote(_ name: String, in subject: Subject) throws -> SubjectFile {
        guard let name = Self.cleaned(name) else { throw SubjectFileError.emptyName }
        let folder = subject.url.appending(path: Self.notesFolder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = freeURL(name, Self.noteExtension, in: folder)
        try Data().write(to: url, options: .withoutOverwriting)
        return SubjectFile(url: url, folder: Self.notesFolder)
    }

    // MARK: Helpers

    /// A name that is safe for a file, or `nil` when nothing is left of it.
    static func cleaned(_ name: String) -> String? {
        var name = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? nil : name
    }

    private func newFolder(_ name: String) throws -> URL {
        guard let name = Self.cleaned(name) else { throw SubjectFileError.emptyName }
        let url = root.appending(path: name, directoryHint: .isDirectory)
        guard !FileManager.default.fileExists(atPath: url.path) else { throw SubjectFileError.nameTaken(name) }
        return url
    }

    private func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private func files(in folder: URL) -> [SubjectFile] {
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
        ) else { return [] }
        var files: [SubjectFile] = []
        while let url = walker.nextObject() as? URL {
            if isFolder(url) {
                if url.lastPathComponent == Self.writingFolder { walker.skipDescendants() }
                continue
            }
            let parents = url.deletingLastPathComponent().pathComponents.suffix(walker.level - 1)
            files.append(SubjectFile(url: url, folder: parents.joined(separator: "/")))
        }
        // Without the extension: "Lecture 1" comes before "Lecture 1 2".
        return files.sorted {
            ($0.folder + "/" + $0.name).localizedStandardCompare($1.folder + "/" + $1.name) == .orderedAscending
        }
    }

    private func copyDocument(_ source: URL, to folder: URL) throws {
        let name = source.deletingPathExtension().lastPathComponent
        guard let document = PDFDocument(url: source), document.pageCount > 0 || document.isLocked else {
            throw SubjectFileError.unreadable(name)
        }
        guard !document.isLocked else { throw SubjectFileError.locked(name) }
        let present = folder.appending(path: "\(name).pdf")
        if FileManager.default.contentsEqual(atPath: source.path, andPath: present.path) { return }
        try FileManager.default.copyItem(at: source, to: freeURL(name, "pdf", in: folder))
    }

    private func freeURL(_ name: String, _ pathExtension: String, in folder: URL) -> URL {
        var url = folder.appending(path: "\(name).\(pathExtension)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appending(path: "\(name) \(number).\(pathExtension)")
            number += 1
        }
        return url
    }
}
