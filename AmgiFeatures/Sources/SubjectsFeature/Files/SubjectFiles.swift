//
//  SubjectFiles.swift
//  SubjectsFeature
//

import DecksFeature
import Foundation
import PDFKit
import Theme

/// One subject: a folder that holds its PDFs and notebooks.
package struct Subject: Identifiable, Hashable, Sendable {
    let url: URL

    package var id: String { url.lastPathComponent }
    package var name: String { url.lastPathComponent }
}

/// A PDF or a notebook inside a subject.
struct SubjectFile: Identifiable, Hashable, Sendable {
    let url: URL
    /// The folder inside the subject; empty at its top level.
    let folder: String

    var id: String { folder + "/" + url.lastPathComponent }
    var name: String { url.deletingPathExtension().lastPathComponent }
    /// For a bar that has more in it.
    var shortName: String { name.count <= 30 ? name : name.prefix(28).trimmingCharacters(in: .whitespaces) + "…" }
    /// Own paper: the pages of a notebook, a board or a map.
    var isNotebook: Bool { SubjectFiles.notebookExtensions.contains(url.pathExtension.lowercased()) }
    var isBoard: Bool { url.pathExtension.lowercased() == SubjectFiles.boardExtension }
    var isMap: Bool { url.pathExtension.lowercased() == SubjectFiles.mapExtension }
}

struct SubjectContents: Equatable, Sendable {
    var documents: [SubjectFile] = []
    var notebooks: [SubjectFile] = []
    /// Slides that newer ones took the place of.
    var oldVersions: [SubjectFile] = []

    var all: [SubjectFile] { documents + notebooks + oldVersions }

    /// The folders that hold documents, the top level first, then the lectures.
    var folders: [String] {
        Set(documents.map(\.folder)).sorted {
            let first = Self.rank($0), second = Self.rank($1)
            return first == second ? $0.localizedStandardCompare($1) == .orderedAscending : first < second
        }
    }

    private static let lectureWords = ["lecture", "slide", "vorlesung", "folien"]

    static func isOfLectures(_ folder: String) -> Bool { lectureWords.contains(where: folder.lowercased().contains) }

    /// Lectures are what one comes for. A number in front of a name is an own
    /// order, and that stays.
    private static func rank(_ folder: String) -> Int {
        guard let start = folder.first else { return 0 }
        let top = folder.prefix { $0 != "/" }.lowercased()
        return !start.isNumber && isOfLectures(top) ? 1 : 2
    }
}

/// What belongs to a subject besides its files. All optional: files of older
/// versions lack the newer ones.
struct SubjectSettings: Codable, Equatable, Sendable {
    var deckID: Int64?
    var deckName: String?
    var colorName: String?
    var examDate: Date?
    /// `nil` until someone said whether more will come.
    var lectures: ComingLectures?
    /// Pairs of files that look like two versions, but both are wanted.
    var apart: Set<NewVersion.ID>?
    /// Since when no cards come from this folder. `nil` for one in use.
    var putAway: Date?
    /// The exam that someone has already said something about.
    var lastExam: Date?

    /// A colour of a newer version that this one does not know is blue.
    var tint: FolderTint { colorName.flatMap(FolderTint.init(rawValue:)) ?? .blue }
}

enum SubjectFileError: LocalizedError {
    case emptyName
    case nameTaken(String)
    case unreadable(String)
    case locked(String)
    case lockedPages(String)
    case damaged(String)
    case noDocuments(String)
    case notAdded([String])
    case noPicture(String)
    case noMap(String)
    case gone(String)
    case sameFile(String)

    var errorDescription: String? {
        switch self {
        case .emptyName: L("Enter a name.")
        case .nameTaken(let name): L("“\(name)” already exists.")
        case .unreadable(let name): L("“\(name)” can't be read as a PDF.")
        case .gone(let name): L("“\(name)” isn't in its folder any more.")
        case .sameFile(let name): L("This is the same file as “\(name)”. Nothing is different.")
        case .noPicture(let name): L("“\(name)” can't be read as a picture.")
        case .noMap(let name): L("“\(name)” can't be read as a map. Save it as OPML in the other app first.")
        case .locked(let name): L("“\(name)” has a password. Open it once and type the password first.")
        case .lockedPages(let name): L("“\(name)” has a password. Save it without one to use its pages here.")
        case .damaged(let name): L("“\(name)” is damaged. The file stays as it is.")
        case .noDocuments(let name): L("There are no PDFs in “\(name)”.")
        case .notAdded(let names): L("These files couldn't be added: \(names.formatted())")
        }
    }
}

/// Everything on disk. The folder is part of the app's documents, so it shows
/// up in the Files app and people can put PDFs in it themselves.
struct SubjectFiles: Sendable {
    static let writingFolder = "Amgi Writing"
    /// For quick notes. It is a folder like the others, only never shown as one.
    static let unsortedFolder = "Not Sorted"
    static let notebooksFolder = "Notebooks"
    /// A notebook is a folder. The Files app shows it as one file.
    static let notebookExtension = "amginotebook"
    static let boardExtension = "amgiboard"
    static let mapExtension = "amgimap"
    static let notebookExtensions = [notebookExtension, boardExtension, mapExtension, OldNote.fileExtension]
    /// Each of them is a folder that looks like one file.
    private static let packages = [notebookExtension, boardExtension, mapExtension]
    private static let settingsFile = "subject.json"

    let root: URL

    init(root: URL = .documentsDirectory.appending(path: "Subjects", directoryHint: .isDirectory)) {
        self.root = root
    }

    var unsorted: Subject { Subject(url: root.appending(path: Self.unsortedFolder, directoryHint: .isDirectory)) }

    // MARK: Subjects

    func subjects() throws -> [Subject] {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return try FileManager.default
            .contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
            .filter { isFolder($0) && $0.lastPathComponent != Self.unsortedFolder }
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

    func settings(of subject: Subject) -> SubjectSettings {
        guard let data = try? Data(contentsOf: subject.url.appending(path: Self.settingsFile)) else { return .init() }
        return (try? JSONDecoder().decode(SubjectSettings.self, from: data)) ?? .init()
    }

    /// Settings that can't be read may still be worth something.
    func canChangeSettings(of subject: Subject) -> Bool {
        guard let data = try? Data(contentsOf: subject.url.appending(path: Self.settingsFile)) else {
            return !FileManager.default.fileExists(atPath: subject.url.appending(path: Self.settingsFile).path(percentEncoded: false))
        }
        return (try? JSONDecoder().decode(SubjectSettings.self, from: data)) != nil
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
            case "pdf" where file.folder == Self.oldVersionsFolder: contents.oldVersions.append(file)
            case "pdf": contents.documents.append(file)
            case _ where file.isNotebook: contents.notebooks.append(file)
            default: break
            }
        }
        return contents
    }

    /// Where a new PDF belongs: to the one that it is a newer version of, and a
    /// lecture to the other lectures. Empty is the top of the folder.
    static func place(for name: String, among there: [SubjectFile]) -> String {
        let key = plainName(name), alike = there.filter { plainName($0.name) == key }
        if !key.isEmpty, alike.count == 1 { return alike[0].folder }
        guard !ExamSheets([SubjectFile(url: URL(filePath: "/\(name).pdf"), folder: "")]).hasSheets else { return "" }
        let lectures = Set(there.map(\.folder).filter(SubjectContents.isOfLectures))
        return lectures.count == 1 ? lectures.first ?? "" : ""
    }

    /// Copies a PDF, or all PDFs of a folder with the folders they are in.
    /// The original stays where it is. What is there already is not added
    /// again, so a folder can be chosen once more when it has new files.
    /// - Returns: those that may take the place of a file that was there.
    @discardableResult
    func add(_ source: URL, to subject: Subject) throws -> [NewVersion] {
        let there = contents(of: subject).documents
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }

        guard isFolder(source) else {
            let place = Self.place(for: source.deletingPathExtension().lastPathComponent, among: there)
            let folder = place.isEmpty ? subject.url : subject.url.appending(path: place, directoryHint: .isDirectory)
            return try copyDocument(source, to: folder).map { [taken(source, by: $0, place, there)].compactMap(\.self) } ?? []
        }
        let documents = files(in: source).filter { $0.url.pathExtension.lowercased() == "pdf" }
        guard !documents.isEmpty else { throw SubjectFileError.noDocuments(source.lastPathComponent) }
        // The chosen folder is usually the subject itself.
        let isSubject = source.lastPathComponent.localizedCaseInsensitiveCompare(subject.name) == .orderedSame
        let base = isSubject ? subject.url : subject.url.appending(path: source.lastPathComponent, directoryHint: .isDirectory)
        // One bad file must not keep the others out.
        var failed: [String] = [], versions: [NewVersion] = []
        for document in documents {
            let target = document.folder.isEmpty ? base : base.appending(path: document.folder, directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                guard let new = try copyDocument(document.url, to: target) else { continue }
                let parents = target.pathComponents.dropFirst(subject.url.pathComponents.count)
                if let version = taken(document.url, by: new, parents.joined(separator: "/"), there) { versions.append(version) }
            } catch {
                failed.append(document.name)
            }
        }
        if !failed.isEmpty { throw SubjectFileError.notAdded(failed) }
        return versions
    }

    /// For good, with what was written on it. What people delete goes to the
    /// trash instead.
    func delete(_ file: SubjectFile, of subject: Subject) throws {
        try FileManager.default.removeItem(at: file.url)
        let writing = writing(on: file, of: subject).url
        if FileManager.default.fileExists(atPath: writing.path) {
            try FileManager.default.removeItem(at: writing)
        }
    }

    /// Keeps the folder a file is in, and moves what was written on it along.
    func rename(_ file: SubjectFile, to name: String, of subject: Subject) throws -> SubjectFile {
        guard let name = Self.cleaned(name) else { throw SubjectFileError.emptyName }
        guard name != file.name else { return file }
        let folder = file.url.deletingLastPathComponent()
        let renamed = SubjectFile(url: folder.appending(path: "\(name).\(file.url.pathExtension)"), folder: file.folder)
        // On a disk that ignores case, "week 1" is there when "Week 1" is.
        let isSame = name.localizedCaseInsensitiveCompare(file.name) == .orderedSame
        guard isSame || !FileManager.default.fileExists(atPath: renamed.url.path) else { throw SubjectFileError.nameTaken(name) }
        let old = writing(on: file, of: subject).url, new = writing(on: renamed, of: subject).url
        let hasWriting = !file.isNotebook && FileManager.default.fileExists(atPath: old.path)
        // Writing of a document that is gone must not end up on this one.
        if hasWriting, !isSame, FileManager.default.fileExists(atPath: new.path) { throw SubjectFileError.nameTaken(name) }
        try FileManager.default.moveItem(at: file.url, to: renamed.url)
        guard hasWriting else { return renamed }
        do {
            try FileManager.default.moveItem(at: old, to: new)
        } catch {
            try? FileManager.default.moveItem(at: renamed.url, to: file.url)
            throw error
        }
        return renamed
    }

    /// Into another folder, with everything written on it. A PDF goes where the
    /// PDFs of the same kind are, when there is such a place.
    /// - Parameter keepsPlace: makes such a place when there is none.
    func move(_ file: SubjectFile, from: Subject, to: Subject, keepsPlace: Bool = false) throws -> SubjectFile {
        guard from != to else { return file }
        let place = file.isNotebook ? Self.notebooksFolder : file.folder
        let kept = to.url.appending(path: place, directoryHint: .isDirectory)
        let folder = file.isNotebook || keepsPlace || isFolder(kept) ? place : ""
        let target = folder.isEmpty ? to.url : kept
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        // Writing of a document that is gone must not end up on this one.
        let url = Self.freeURL(file.name, file.url.pathExtension, in: target) { url in
            let writing = writing(on: SubjectFile(url: url, folder: folder), of: to).url
            return !FileManager.default.fileExists(atPath: writing.path)
        }
        let new = SubjectFile(url: url, folder: folder)
        let oldWriting = writing(on: file, of: from).url, newWriting = writing(on: new, of: to).url
        let hasWriting = !file.isNotebook && FileManager.default.fileExists(atPath: oldWriting.path)
        if hasWriting {
            try FileManager.default.createDirectory(at: newWriting.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        try FileManager.default.moveItem(at: file.url, to: new.url)
        guard hasWriting else { return new }
        do {
            try FileManager.default.moveItem(at: oldWriting, to: newWriting)
        } catch {
            try? FileManager.default.moveItem(at: new.url, to: file.url)
            throw error
        }
        return new
    }

    /// The folder with the ink. A notebook is that folder itself.
    func writing(on file: SubjectFile, of subject: Subject) -> WritingFolder {
        if file.isNotebook { return WritingFolder(url: file.url, keepsOlder: true) }
        var url = subject.url.appending(path: Self.writingFolder, directoryHint: .isDirectory)
        if !file.folder.isEmpty { url.append(path: file.folder, directoryHint: .isDirectory) }
        return WritingFolder(url: url.appending(path: file.url.lastPathComponent, directoryHint: .isDirectory), keepsOlder: true)
    }

    /// Quick notes and other files without a folder, the newest first.
    func unsortedFiles() -> [SubjectFile] {
        let contents = contents(of: unsorted)
        return (contents.notebooks + contents.documents).map { ($0, changed($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    func changed(_ file: SubjectFile) -> Date {
        let url = file.isNotebook ? file.url.appending(path: "index.json") : file.url
        return (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    // MARK: Notebooks

    /// - Parameter name: without one it says what it is and from which day.
    func createNotebook(_ name: String, _ notebook: Notebook = .new(), in subject: Subject) throws -> SubjectFile {
        let name = Self.cleaned(name) ?? (notebook.isBoard ? NotebookKind.board : .pages).usualName()
        let folder = subject.url.appending(path: Self.notebooksFolder, directoryHint: .isDirectory)
        let url = Self.freeURL(name, notebook.isBoard ? Self.boardExtension : Self.notebookExtension, in: folder)
        try WritingFolder(url: url).save(WritingIndex(notebook: notebook))
        return SubjectFile(url: url, folder: Self.notebooksFolder)
    }

    /// A map lies on the free page of a board, with its first box in the middle.
    /// - Parameters:
    ///   - name: without one, the first words in the middle box become it.
    ///   - fill: what is on it from the start.
    func createMap(
        _ name: String, on board: Notebook = .board(paper: .map), in subject: Subject, fill: (inout MindMap) -> Void = { _ in }
    ) throws -> SubjectFile {
        let own = Self.cleaned(name)
        let folder = subject.url.appending(path: Self.notebooksFolder, directoryHint: .isDirectory)
        let url = Self.freeURL(own ?? NotebookKind.map.usualName(), Self.mapExtension, in: folder)
        var index = WritingIndex(notebook: board)
        var map = MindMap(title: own ?? "", on: board)
        if own == nil { map.usualName = url.deletingPathExtension().lastPathComponent }
        fill(&map)
        index.map = map
        try WritingFolder(url: url).save(index)
        return SubjectFile(url: url, folder: Self.notebooksFolder)
    }

    /// A notebook, board or map once more, beside the first one.
    func copy(_ file: SubjectFile, of subject: Subject) throws -> SubjectFile {
        let file = try upgraded(file), folder = file.url.deletingLastPathComponent()
        let url = Self.freeURL(L("\(file.name) copy"), file.url.pathExtension, in: folder)
        try FileManager.default.copyItem(at: file.url, to: url)
        // What the first one was before does not belong to the new one.
        for name in [WritingHistory.folderName, MemoryMap.folderName] {
            let older = url.appending(path: name, directoryHint: .isDirectory)
            if FileManager.default.fileExists(atPath: older.path) { try FileManager.default.removeItem(at: older) }
        }
        // Links lead to the first one, and a lecture keeps the map it has.
        let written = WritingFolder(url: url)
        var index = written.loadNotebook()
        index.id = nil
        index.map?.about = nil
        index.map?.isOfFolder = false
        try written.save(index)
        return SubjectFile(url: url, folder: file.folder)
    }

    /// Makes a map from the file of another map app.
    func addMap(from source: URL, to subject: Subject) throws -> SubjectFile {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
        let name = source.deletingPathExtension().lastPathComponent
        guard let read = MapReader.map(from: try Data(contentsOf: source), name: name, center: .zero) else { throw SubjectFileError.noMap(name) }
        return try createMap(name, in: subject) { map in
            let center = map.center
            map = read
            map.center = center
        }
    }

    /// Makes a notebook of a note of an older version. The old file goes only
    /// when the notebook with the same ink is there.
    func upgraded(_ file: SubjectFile) throws -> SubjectFile {
        guard file.url.pathExtension.lowercased() == OldNote.fileExtension else { return file }
        let note: OldNote
        do {
            note = try OldNote(data: try Data(contentsOf: file.url))
        } catch {
            throw SubjectFileError.damaged(file.name)
        }
        let folder = file.url.deletingLastPathComponent()
        let url = Self.freeURL(file.name, Self.notebookExtension, in: folder)
        let written = WritingFolder(url: url)
        do {
            try note.write(to: written)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        try FileManager.default.removeItem(at: file.url)
        return SubjectFile(url: url, folder: file.folder)
    }

    // MARK: Helpers

    /// A name that is safe for a file, or `nil` when nothing is left of it.
    static func cleaned(_ name: String) -> String? {
        var name = name
            .replacing(#/(\d):(\d)/#) { "\($0.1).\($0.2)" }
            .replacingOccurrences(of: ": ", with: " - ")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? nil : name
    }

    private func newFolder(_ name: String) throws -> URL {
        guard let name = Self.cleaned(name) else { throw SubjectFileError.emptyName }
        let url = root.appending(path: name, directoryHint: .isDirectory)
        let isReserved = name.localizedCaseInsensitiveCompare(Self.unsortedFolder) == .orderedSame
        guard !isReserved, !FileManager.default.fileExists(atPath: url.path) else { throw SubjectFileError.nameTaken(name) }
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
            let isPackage = Self.packages.contains(url.pathExtension.lowercased())
            if isFolder(url) {
                if isPackage || url.lastPathComponent == Self.writingFolder { walker.skipDescendants() }
                if !isPackage { continue }
            } else if isPackage {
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

    private func taken(_ source: URL, by new: URL, _ folder: String, _ there: [SubjectFile]) -> NewVersion? {
        version(of: SubjectFile(url: new, folder: folder), called: source.deletingPathExtension().lastPathComponent, there: there)
    }

    /// - Returns: where it is now, or `nil` when it was there already.
    func copyDocument(_ source: URL, to folder: URL) throws -> URL? {
        let name = source.deletingPathExtension().lastPathComponent
        guard let document = PDFDocument(url: source), document.pageCount > 0 || document.isLocked else {
            throw SubjectFileError.unreadable(name)
        }
        let present = folder.appending(path: "\(name).pdf")
        if FileManager.default.contentsEqual(atPath: source.path, andPath: present.path) { return nil }
        let url = Self.freeURL(name, "pdf", in: folder)
        try FileManager.default.copyItem(at: source, to: url)
        return url
    }

    static func freeURL(
        _ name: String, _ pathExtension: String, in folder: URL, isFree: (URL) -> Bool = { _ in true }
    ) -> URL {
        var url = folder.appending(path: "\(name).\(pathExtension)")
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) || !isFree(url) {
            url = folder.appending(path: "\(name) \(number).\(pathExtension)")
            number += 1
        }
        return url
    }
}
