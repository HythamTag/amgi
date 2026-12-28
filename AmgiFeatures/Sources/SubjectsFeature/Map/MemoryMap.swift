//
//  MemoryMap.swift
//  SubjectsFeature
//

import Foundation
import Observation
import Theme

/// A map that someone draws again from memory, on empty paper. Only then it
/// lies beside the real one, with what was missing.
@Observable @MainActor
final class MemoryMap: Identifiable {
    /// In the folder of the map, so that someone can go on another day.
    nonisolated static let folderName = "From Memory"

    let name: String
    let mine: DocumentModel
    /// A copy to look at: nothing in it can be changed.
    private(set) var real: DocumentModel?
    private(set) var comparison: MapComparison?
    /// The writing in the boxes becomes type, or it could not be compared.
    private(set) var isReading = false
    private(set) var isKept = false
    var error: String?

    @ObservationIgnored private let map: MindMap
    @ObservationIgnored private let source: DocumentModel

    /// - Returns: `nil` without a map.
    init?(of model: DocumentModel) throws {
        guard let map = model.map?.map else { return nil }
        model.save()
        source = model
        self.map = map
        name = model.file.name
        let folder = WritingFolder(url: model.folder.url.appending(path: Self.folderName, directoryHint: .isDirectory))
        if folder.loadIndex().map == nil { try Self.begin(map, of: model, in: folder) }
        mine = DocumentModel(file: model.file, folder: folder, subject: model.subject)
        mine.colour = model.colour
        mine.setMode(.write)
    }

    /// Only what the map is about is there.
    private static func begin(_ map: MindMap, of model: DocumentModel, in folder: WritingFolder) throws {
        let board = Notebook.board(paper: model.index.notebook?.pages.first?.paper ?? .map)
        var index = WritingIndex(notebook: board)
        index.map = MindMap(title: map.middle.shownName, on: board)
        try folder.save(index)
    }

    var isEmpty: Bool { mine.map.map { $0.map.boxes.count < 2 && $0.ink.isEmpty } ?? true }

    /// Empty paper again.
    func startAgain() {
        mine.save()
        dropCopy()
        comparison = nil
        isKept = false
        do {
            try FileManager.default.removeItem(at: mine.folder.url)
            try Self.begin(map, of: source, in: mine.folder)
        } catch {
            self.error = error.localizedDescription
        }
        mine.reload()
        mine.map?.isFixed = false
        mine.setMode(.write)
    }

    // MARK: Compare

    func compare() async {
        guard !isReading, comparison == nil else { return }
        isReading = true
        defer { isReading = false }
        await mine.map?.pen.readAll()
        mine.save()
        guard let drawn = mine.map?.map else { return }
        do {
            real = try source.copyToLookAt()
        } catch {
            self.error = error.localizedDescription
            return
        }
        mine.setMode(.read)
        mine.map?.isFixed = true
        comparison = MapComparison(of: map, with: drawn)
        showMissing()
    }

    /// Someone had a box that the app did not find, or the other way round.
    func toggle(_ id: UUID) {
        comparison?.toggle(id)
        showMissing()
    }

    /// Everything that was there is pale on the real map.
    private func showMissing() {
        guard let missing = comparison?.missing else { return }
        real?.map?.found = missing.isEmpty ? nil : Set(missing).union([map.middle.id])
    }

    func box(_ id: UUID) -> MapBox? { map[id] }

    /// The missing boxes with something in them, to ask for that.
    var test: MapTest? {
        guard let missing = comparison?.missing else { return nil }
        let test = MapTest(of: map, only: Set(missing))
        return test.asked.isEmpty ? nil : test
    }

    // MARK: Afterwards

    var canBeKept: Bool { source.maps != nil && !isKept && !isEmpty }

    /// It becomes a map of the folder.
    func keep() {
        guard let maps = source.maps else { return }
        mine.save()
        do {
            _ = try maps.files.keep(mine.folder, as: L("\(name) from memory"), in: maps.subject)
            isKept = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The next time starts with empty paper.
    func throwAway() { mine.drop() }

    /// What is not done yet stays for the next time.
    func close() {
        if comparison == nil { mine.save() }
        dropCopy()
    }

    private func dropCopy() {
        guard let real else { return }
        self.real = nil
        try? FileManager.default.removeItem(at: real.folder.url.deletingLastPathComponent())
    }
}

extension DocumentModel {
    /// As it is now, from a folder of its own, so looking changes nothing.
    func copyToLookAt() throws -> DocumentModel {
        save()
        let manager = FileManager.default, own = folder.url
        let copy = URL.temporaryDirectory
            .appending(path: "To Look At/\(UUID().uuidString)", directoryHint: .isDirectory)
            .appending(path: own.lastPathComponent, directoryHint: .isDirectory)
        try manager.createDirectory(at: copy, withIntermediateDirectories: true)
        for url in try manager.contentsOfDirectory(at: own, includingPropertiesForKeys: [.isRegularFileKey]) {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            try manager.copyItem(at: url, to: copy.appending(path: url.lastPathComponent))
        }
        let model = DocumentModel(file: file, folder: WritingFolder(url: copy), subject: subject)
        model.keepsPlace = false
        model.colour = colour
        model.setMode(.read)
        model.map?.isFixed = true
        return model
    }
}

extension SubjectFiles {
    /// What was drawn from memory becomes a map of its own.
    func keep(_ drawn: WritingFolder, as name: String, in subject: Subject) throws -> SubjectFile {
        let folder = subject.url.appending(path: Self.notebooksFolder, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Self.freeURL(name, Self.mapExtension, in: folder)
        try FileManager.default.copyItem(at: drawn.url, to: url)
        let kept = WritingFolder(url: url)
        var index = kept.loadNotebook()
        index.id = nil
        try kept.save(index)
        return SubjectFile(url: url, folder: Self.notebooksFolder)
    }
}
